{-# LANGUAGE OverloadedStrings #-}

{- | Compares the library with answers that came from somewhere else. Some are formulas, some
add up every case and some are printed in a book. It prints them side by side and fails if
one is off.

    cabal run exact
-}
module Main (main) where

import Control.Monad (forM, replicateM)
import Control.Monad.Primitive (RealWorld)
import Credence.Demo (runDemo)
import Credence.Distribution (bernoulliDist, categoricalDist, gammaDist, logDensityDist, normalDist)
import Credence.Inference.Importance (importanceSamples, posteriorMeanVariance)
import Credence.Inference.MH (mhChain)
import Credence.Model (Model, observe, sample)
import Credence.Model.Mixture (gaussianMixture)
import Credence.Wire (Dataset (..), Frame (..), Method (..), RunRequest (..))
import Data.Aeson (FromJSON (..), eitherDecodeFileStrict, withObject, (.:))
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (dropWhileEnd, foldl', tails)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as VU
import System.Exit (exitFailure)
import System.Random.MWC (Gen, initialize)
import Text.Printf (printf)

-- | A mean and a standard deviation.
type Answer = (Double, Double)

data Row = Row
    { rowName :: String
    , rowExact :: Answer
    , rowShown :: [Answer]
    -- ^ What each method got, in the order of the columns.
    , rowReported :: [Answer]
    -- ^ The numbers a web page prints next to its picture. Checked, not printed here.
    }

main :: IO ()
main = do
    pages <- either fail pure =<< eitherDecodeFileStrict "web/lib/samples.json"
    -- The same seed every time, so everyone who runs this sees the same numbers.
    gen <- initialize (VU.singleton 2026)
    demos <- mapM (demoRows gen) (pages :: Map String Page)
    others <- otherRows gen
    let target = demos Map.! "tracking"
        guessed = concat (Map.delete "tracking" demos)
    table "What the web pages draw" ["importance", "metropolis"] guessed
    table "The moving target" ["particle filter"] target
    table "Other small models" ["importance", "metropolis"] others
    if all agrees (guessed <> target <> others)
        then putStrLn "Every estimate is within 0.3 standard deviations."
        else putStrLn "At least one estimate is off." >> exitFailure

table :: String -> [String] -> [Row] -> IO ()
table title methods rows = mapM_ (putStrLn . dropWhileEnd (== ' ')) (header : map line rows)
  where
    header = printf "%-34s" title <> concatMap (printf "%-18s") ("exact" : methods)
    line row =
        printf "  %-30s" (rowName row)
            <> concatMap (uncurry (printf "%7.3f +- %-7.3f")) (rowExact row : rowShown row)
            <> (if agrees row then "" else "<- off")

{- | Whether every estimate is within 0.3 standard deviations, and as spread out to within
the same. The groups need that much room. Only about a hundred of their importance samples
count, so their averages wander by a tenth.
-}
agrees :: Row -> Bool
agrees row = all close (rowShown row <> rowReported row)
  where
    (mean, sd) = rowExact row
    close (mean', sd') = abs (mean' - mean) < 0.3 * sd && abs (sd' - sd) < 0.3 * sd

-- | The mean and spread of some values, each with a weight.
weigh :: [(Double, Double)] -> Answer
weigh cases = (mean, sqrt (squares / total - mean * mean))
  where
    (total, values, squares) = foldl' add (0, 0, 0) cases
    add (!t, !v, !s) (w, x) = (t + w, v + w * x, s + w * x * x)
    mean = values / total

-- * The web pages, on the data they open with

data Page = Page Dataset Int

instance FromJSON Page where
    parseJSON = withObject "page" $ \o -> Page <$> o .: "dataset" <*> o .: "samples"

demoRows :: Gen RealWorld -> Page -> IO [Row]
demoRows gen (Page dataset samples) = case dataset of
    Coin flips ->
        both [("coin: chance of heads", betaExact (2 + count flips) (2 + count (map not flips)))]
    Regression points ->
        both [("line: slope", slopeExact 0 3 1 points)]
    Localization readings ->
        -- A reading is a point at x = 1 on a line whose slope is the position.
        both [("hidden position", slopeExact 0 5 1 (map (1,) readings))]
    Mixture numbers ->
        both (zip ["groups: first middle", "groups: second", "groups: third"] (middlesExact 3 10 0.7 numbers))
    Tracking readings -> do
        frames <- run Importance
        pure
            [ Row
                ("after " <> show step <> " readings")
                exact
                [weigh (map (1,) (frameDraws frame))]
                (zip (frameMeans frame) (frameSds frame))
            | (step, frame, exact) <- zip3 [1 :: Int ..] frames (kalman readings)
            , step `mod` 10 == 0
            ]
  where
    count = fromIntegral . length . filter id
    both unknowns = do
        runs <- forM [Importance, MH] run
        pure
            [ Row name exact (map (drawn i) runs) (map (reported i) runs)
            | (i, (name, exact)) <- zip [0 ..] unknowns
            ]
      where
        reported i frames = (frameMeans (last frames) !! i, frameSds (last frames) !! i)
        -- The first frame of a chain shows it walking in from the prior.
        drawn i frames =
            weigh [(1, x) | f <- drop 1 frames, (j, x) <- zip (cycle [0 .. length unknowns - 1]) (frameDraws f), j == i]
    run method = do
        frames <- newIORef []
        runDemo (RunRequest method dataset samples) gen (\f -> modifyIORef' frames (f :))
        reverse <$> readIORef frames

betaExact :: Double -> Double -> Answer
betaExact a b = (a / (a + b), sqrt (a * b / ((a + b) ^ (2 :: Int) * (a + b + 1))))

-- | The slope of a line through the origin, with a Normal prior and Normal noise.
slopeExact :: Double -> Double -> Double -> [(Double, Double)] -> Answer
slopeExact priorMean priorSd noise points = (variance * (priorMean / priorSd ** 2 + xy / noise ** 2), sqrt variance)
  where
    variance = 1 / (1 / priorSd ** 2 + xx / noise ** 2)
    xx = sum [x * x | (x, _) <- points]
    xy = sum [x * y | (x, y) <- points]

{- | The middle of every group, lowest first, by trying each combination of middles on a
grid 0.1 apart. It never has to decide which point belongs to which group.
-}
middlesExact :: Int -> Double -> Double -> [Double] -> [Answer]
middlesExact groups priorSd noise numbers =
    [weigh [(weight ms, fst (ms !! i)) | ms <- choose groups grid] | i <- [0 .. groups - 1]]
  where
    bell sd x = exp (-(x * x / (2 * sd * sd)))
    grid = [(m, VU.fromList [bell noise (x - m) | x <- numbers]) | m <- [-12, -11.9 .. 12]]
    weight ms = product (map (bell priorSd . fst) ms) * VU.product (foldr1 (VU.zipWith (+)) (map snd ms))

choose :: Int -> [a] -> [[a]]
choose 0 _ = [[]]
choose k xs = [x : rest | x : later <- tails xs, rest <- choose (k - 1) later]

-- | Where the target is after each reading, from the scalar Kalman filter.
kalman :: [Double] -> [Answer]
kalman = map (fmap sqrt) . drop 1 . scanl update (0, 1)
  where
    update (mean, variance) reading = (mean + gain * (reading - mean), (1 - gain) * moved)
      where
        moved = variance + 0.6 * 0.6
        gain = moved / (moved + 1)

-- * Other models

otherRows :: Gen RealWorld -> IO [Row]
otherRows gen =
    sequence
        [ both "was the cab blue?" (yes (12 / 29)) cab
        , both "did it rain?" (yes 0.7079) wetGrass
        , both "rain on the second day?" (yes 0.8834) umbrellas
        , both "prize behind the other door?" (yes (2 / 3)) otherDoor
        , both "how many tanks?" tanksExact tanks
        , both "buses an hour" (4, sqrt 22 * 2 / 11) buses
        , both "slope, with an intercept" slopeWithIntercept intercept
        , both "two groups: lower middle" (head (middlesExact 2 5 1 twoGroups)) lowerMiddle
        , importanceOnly "which die roll?" dieExact dieRoll
        ]
  where
    n = 200000
    both name exact model = do
        weighted <- importanceSamples n model gen
        (chain, _) <- mhChain n model gen
        let settled = V.drop (n `div` 10) chain
        pure (Row name exact [fmap sqrt (posteriorMeanVariance weighted id), weigh (map (1,) (V.toList settled))] [])
    importanceOnly name exact model = do
        weighted <- importanceSamples n model gen
        pure (Row name exact [fmap sqrt (posteriorMeanVariance weighted id)] [])

-- | The answer to a yes-or-no question, counting yes as 1.
yes :: Double -> Answer
yes p = (p, sqrt (p * (1 - p)))

oneIf :: Bool -> Double
oneIf b = if b then 1 else 0

{- | A cab hit someone. 15% of the cabs in town are blue, and a witness who gets colours
right 80% of the time says it was blue. Tversky and Kahneman (1982) make it 12/29.
-}
cab :: Model Double
cab = do
    blue <- sample (bernoulliDist 0.15)
    observe (log (if blue then 0.8 else 0.2))
    pure (oneIf blue)

{- | The grass is wet, either from rain or from a sprinkler that's mostly left off when it's
cloudy. Murphy's introduction to Bayesian networks (1998) gives 0.7079.
-}
wetGrass :: Model Double
wetGrass = do
    cloudy <- sample (bernoulliDist 0.5)
    sprinkler <- sample (bernoulliDist (if cloudy then 0.1 else 0.5))
    rain <- sample (bernoulliDist (if cloudy then 0.8 else 0.2))
    observe (log (if sprinkler && rain then 0.99 else if sprinkler || rain then 0.9 else 0))
    pure (oneIf rain)

{- | Someone indoors sees an umbrella two days in a row. Russell and Norvig's textbook,
"Artificial Intelligence: A Modern Approach", gives 0.883.
-}
umbrellas :: Model Double
umbrellas = do
    before <- sample (bernoulliDist 0.5)
    first <- day before
    oneIf <$> day first
  where
    day rainedBefore = do
        rain <- sample (bernoulliDist (if rainedBefore then 0.7 else 0.3))
        observe (log (if rain then 0.9 else 0.2))
        pure rain

-- | Monty Hall. You pick door 0 and the host, who knows, opens door 2.
otherDoor :: Model Double
otherDoor = do
    prize <- sample (categoricalDist (VU.replicate 3 1))
    observe (log ([1 / 2, 1, 0] !! prize))
    pure (oneIf (prize == 1))

-- | Four captured tanks are numbered 19, 40, 42 and 60. How many did the factory make?
tanks :: Model Double
tanks = do
    made <- (+ 1) . fromIntegral <$> sample (categoricalDist (VU.replicate 1000 1))
    observe (if made < 60 then -(1 / 0) else -(4 * log made))
    pure made

tanksExact :: Answer
tanksExact = weigh [(1 / made ^ (4 :: Int), made) | made <- [60 .. 1000]]

-- | 3, 5, 2, 4 and 6 buses came in five hours. The exact answer is Gamma(22, 2/11).
buses :: Model Double
buses = do
    rate <- sample (gammaDist 2 2)
    mapM_ (\k -> observe (k * log rate - rate)) [3, 5, 2, 4, 6]
    pure rate

-- | A line that doesn't have to go through the origin, so there are two unknowns.
intercept :: Model Double
intercept = do
    a <- sample (normalDist 0 5)
    b <- sample (normalDist 0 5)
    mapM_ (\(x, y) -> observe (logDensityDist (normalDist (a + b * x) 1) y)) linePoints
    pure b

linePoints :: [(Double, Double)]
linePoints = [(-2, -2.9), (-1, -1.2), (0, 1.1), (1, 2.8), (2, 5.2)]

-- | Solved as two equations in two unknowns.
slopeWithIntercept :: Answer
slopeWithIntercept = ((p * xy - q * y) / det, sqrt (p / det))
  where
    p = 1 / 25 + fromIntegral (length linePoints)
    r = 1 / 25 + sum [x * x | (x, _) <- linePoints]
    q = sum (map fst linePoints)
    y = sum (map snd linePoints)
    xy = sum [x * v | (x, v) <- linePoints]
    det = p * r - q * q

-- | Two groups close enough to overlap, guessing the group of every point as well.
lowerMiddle :: Model Double
lowerMiddle = minimum <$> gaussianMixture 0 5 [1, 1] 1 twoGroups

twoGroups :: [Double]
twoGroups = [-1.8, -1.1, 0.4, 1.3, 2.2]

-- | Roll a die and flip that many coins. Three came up heads, so what was the roll?
dieRoll :: Model Double
dieRoll = do
    roll <- (+ 1) <$> sample (categoricalDist (VU.replicate 6 1))
    heads <- length . filter id <$> replicateM roll (sample (bernoulliDist 0.5))
    observe (if heads == 3 then 0 else -(1 / 0))
    pure (fromIntegral roll)

-- | The chance of three heads in 3, 4, 5 and 6 flips.
dieExact :: Answer
dieExact = weigh [(1 / 8, 3), (4 / 16, 4), (10 / 32, 5), (20 / 64, 6)]
