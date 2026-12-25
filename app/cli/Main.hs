{- | How often does a coin land heads? Give it some flips and it prints its estimate next to
the exact answer.

    cabal run credence -- --flips HHTHT

Every run draws new random numbers, so the estimate moves a little from one to the next.
-}
module Main (main) where

import Credence.Inference.Importance (importanceSamples, posteriorMeanVariance)
import Credence.Model (coinModel)
import Data.List (sortOn)
import Data.Vector qualified as V
import Options.Applicative (
    Parser,
    ParserInfo,
    auto,
    execParser,
    fullDesc,
    header,
    help,
    helper,
    info,
    long,
    metavar,
    option,
    progDesc,
    showDefault,
    strOption,
    value,
    (<**>),
 )
import System.Exit (ExitCode (ExitFailure), exitWith)
import System.IO (hPutStrLn, stderr)
import System.Random.MWC (createSystemRandom)
import Text.Printf (printf)

data Options = Options
    { optFlips :: String
    , optPriorA :: Double
    , optPriorB :: Double
    , optParticles :: Int
    }

options :: Parser Options
options =
    Options
        <$> strOption
            ( long "flips"
                <> metavar "HHTHT"
                <> help "The flips, H for heads and T for tails"
            )
        <*> option
            auto
            ( long "prior-a"
                <> metavar "A"
                <> value 2.0
                <> showDefault
                <> help "Heads to pretend you've already seen"
            )
        <*> option
            auto
            ( long "prior-b"
                <> metavar "B"
                <> value 2.0
                <> showDefault
                <> help "Tails to pretend you've already seen"
            )
        <*> option
            auto
            ( long "particles"
                <> metavar "N"
                <> value 100000
                <> showDefault
                <> help "How many guesses to make"
            )

optionsInfo :: ParserInfo Options
optionsInfo =
    info
        (options <**> helper)
        ( fullDesc
            <> progDesc "Estimate how often a coin lands heads, next to the exact answer"
            <> header "credence: how often does this coin land heads?"
        )

parseFlips :: String -> Either String [Bool]
parseFlips = traverse one
  where
    one c
        | c `elem` "Hh" = Right True
        | c `elem` "Tt" = Right False
        | otherwise = Left ("not a coin flip: " <> show c <> " (use H or T)")

-- | The value below which a fraction @p@ of the weight lies.
quantile :: Double -> V.Vector (Double, Double) -> Double
quantile p samples = walk 0 sorted
  where
    heaviest = maximum (V.map snd samples)
    sorted = [(x, exp (w - heaviest)) | (x, w) <- sortOn fst (V.toList samples)]
    target = p * sum (map snd sorted)
    walk _ [] = fst (last sorted)
    walk below ((x, w) : rest)
        | below + w >= target = x
        | otherwise = walk (below + w) rest

dieWith :: String -> IO a
dieWith msg = do
    hPutStrLn stderr ("error: " <> msg)
    exitWith (ExitFailure 1)

validate :: Options -> IO ()
validate opts
    | optParticles opts <= 0 = dieWith "particles must be a positive integer"
    | optPriorA opts <= 0 = dieWith "prior-a must be positive"
    | optPriorB opts <= 0 = dieWith "prior-b must be positive"
    | otherwise = pure ()

main :: IO ()
main = do
    opts <- execParser optionsInfo
    validate opts
    flips <- either dieWith pure (parseFlips (optFlips opts))
    gen <- createSystemRandom
    samples <- importanceSamples (optParticles opts) (coinModel (optPriorA opts) (optPriorB opts) flips) gen
    let heads = length (filter id flips)
        tails = length flips - heads
        -- The exact answer is Beta(a, b).
        a = optPriorA opts + fromIntegral heads
        b = optPriorB opts + fromIntegral tails
        exactMean = a / (a + b)
        exactVariance = a * b / ((a + b) * (a + b) * (a + b + 1))
        (mean, variance) = posteriorMeanVariance samples id
    printf "%d heads, %d tails, %d guesses\n\n" heads tails (optParticles opts)
    printf "                     estimated      exact\n"
    printf "  chance of heads    %9.4f  %9.4f\n" mean exactMean
    printf "  give or take       %9.4f  %9.4f\n" (sqrt variance) (sqrt exactVariance)
    printf "\n95%% of the weight is between %.3f and %.3f.\n" (quantile 0.025 samples) (quantile 0.975 samples)
