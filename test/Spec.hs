module Main (main) where

import Control.Exception (bracket)
import Control.Monad (replicateM, replicateM_)
import Control.Monad.ST (runST)
import Credence (logSumExp)
import Credence.Demo (runDemo)
import Credence.Distribution (
    Dist (..),
    bernoulliDist,
    betaDist,
    categoricalDist,
    gammaDist,
    normalDist,
    uniformDist,
 )
import Credence.Inference.Importance (
    importanceSamples,
    normalizedLogWeights,
    posteriorMean,
    posteriorMeanVariance,
 )
import Credence.Inference.MH (mhChain)
import Credence.Inference.SMC (
    CloudStep (..),
    FilterStep (..),
    StateSpace (..),
    effectiveSampleSize,
    particleCloud,
    particleFilter,
    systematicResample,
 )
import Credence.Model (Model (..), coinModel, observe, sample)
import Credence.Model.Localization (localize)
import Credence.Model.Mixture (gaussianMixtureCollapsed)
import Credence.Model.Regression (linearRegression)
import Credence.Model.Tracking (
    trackR,
    trackingModel,
    trajectoryObservations,
    trueTrajectory,
 )
import Credence.Trace (traceAddresses, traceModel)
import Credence.Wire (
    Dataset (..),
    Frame (..),
    Method (..),
    RequestError (..),
    RunRequest (..),
    maxDatasetLength,
    maxSamples,
    validateRunRequest,
 )
import Data.Aeson (Value, decode, encode)
import Data.ByteString qualified as B
import Data.ByteString.Char8 qualified as C
import Data.ByteString.Lazy.Char8 qualified as L
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (sort)
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as VU
import Data.Word (Word32)
import Engine (engine)
import Network.Socket (
    Family (AF_INET),
    SockAddr (SockAddrInet),
    Socket,
    SocketType (Stream),
    close,
    connect,
    defaultProtocol,
    socket,
    tupleToHostAddress,
 )
import Network.Socket.ByteString (recv, sendAll)
import Network.Wai.Handler.Warp (Port, testWithApplication)
import Statistics.Distribution (logDensity, logProbability, mean, variance)
import Statistics.Distribution.Beta (betaDistr)
import Statistics.Distribution.Binomial (binomial)
import Statistics.Distribution.Gamma (gammaDistr)
import Statistics.Distribution.Normal (normalDistr)
import Statistics.Distribution.Uniform (uniformDistr)
import System.Random.MWC (initialize)
import System.Timeout (timeout)
import Test.Tasty (TestTree, defaultMain, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

main :: IO ()
main = defaultMain tests

-- A wrong sampler still draws a smooth, believable picture, so nearly everything here is
-- held to an answer that was worked out some other way.
tests :: TestTree
tests =
    testGroup
        "credence"
        [ logSumExpTests
        , densityTests
        , supportTests
        , momentTests
        , modelTests
        , importanceTests
        , conjugateTests
        , mhTraceTests
        , mhDetailedBalanceTests
        , mhConjugateTests
        , normalNormalTests
        , crossSeedRegressionTests
        , localizationRecoveryTests
        , smcSanityTests
        , trackingRecoveryTests
        , mixtureRecoveryTests
        , demoTests
        , wireTests
        , requestValidationTests
        , engineTests
        , posteriorMomentTests
        , trackingTotalityTests
        ]

-- | Runs a model that never samples, adding up its observes on the way.
runObserves :: Model a -> (a, Double)
runObserves = go 0
  where
    go :: Double -> Model b -> (b, Double)
    go !w (Pure x) = (x, w)
    go !_ (Sample _ _) = error "runObserves: these models must not sample"
    go !w (Observe dw m) = go (w + dw) m

-- The laws are written out in full, so hlint would like to simplify the tests away.
{-# ANN modelTests ("HLint: ignore Monad law, left identity" :: String) #-}
{-# ANN modelTests ("HLint: ignore Monad law, right identity" :: String) #-}
{-# ANN modelTests ("HLint: ignore Use >=>" :: String) #-}
modelTests :: TestTree
modelTests =
    testGroup
        "model monad"
        [ testCase "observe accumulates in bind order" $ do
            let m = observe 1.5 >> observe 2.0 >> observe (-0.5) >> pure (9 :: Int)
                (result, totalW) = runObserves m
            assertBool ("result is 9: " <> show result) (result == 9)
            assertBool ("weight is 3.0: " <> show totalW) (abs (totalW - 3.0) < 1e-12)
        , testCase "left identity: pure x >>= f == f x" $ do
            let f x = observe (2 * x) >> pure x
                (r1, w1) = runObserves (pure (7 :: Double) >>= f)
                (r2, w2) = runObserves (f 7)
            assertBool "left identity result" (r1 == r2)
            assertBool "left identity weight" (abs (w1 - w2) < 1e-12)
        , testCase "right identity: m >>= pure == m" $ do
            let m = observe 3 >> pure (5 :: Int)
                (r1, w1) = runObserves (m >>= pure)
                (r2, w2) = runObserves m
            assertBool "right identity result" (r1 == r2)
            assertBool "right identity weight" (abs (w1 - w2) < 1e-12)
        , testCase "associativity: (m >>= f) >>= g == m >>= (\\x -> f x >>= g)" $ do
            let m = observe 1 >> pure (2 :: Int)
                f x = observe (fromIntegral x) >> pure (x + 1)
                g y = observe (fromIntegral y) >> pure (y * 2)
                (rl, wl) = runObserves ((m >>= f) >>= g)
                (rr, wr) = runObserves (m >>= (\x -> f x >>= g))
            assertBool "associativity result" (rl == rr)
            assertBool "associativity weight" (abs (wl - wr) < 1e-12)
        ]

logSumExpTests :: TestTree
logSumExpTests =
    testGroup
        "logSumExp"
        [ testCase "sum of three zero-logs is log 3" $
            assertBool
                "result within tolerance of log 3"
                (abs (logSumExp (VU.fromList [0, 0, 0]) - log 3) < 1e-12)
        ]

-- | Two ways of computing the same number, so they only differ by rounding.
assertCloseDensity :: String -> Double -> Double -> IO ()
assertCloseDensity name ours reference =
    assertBool
        (name <> ": ours=" <> show ours <> " reference=" <> show reference)
        (abs (ours - reference) < 1e-9)

-- | The densities alone, without the samplers, against the statistics package.
densityTests :: TestTree
densityTests =
    testGroup
        "log-density vs statistics"
        [ testCase "Bernoulli(0.3) at True and False vs binomial 1 p" $ do
            let p = 0.3
                d = bernoulliDist p
                ref = binomial 1 p
            assertCloseDensity "Bernoulli True" (logDensityDist d True) (logProbability ref 1)
            assertCloseDensity "Bernoulli False" (logDensityDist d False) (logProbability ref 0)
        , testCase "Beta(2,5) at x=0.3 vs betaDistr" $ do
            let (a, b, x) = (2, 5, 0.3)
            assertCloseDensity
                "Beta"
                (logDensityDist (betaDist a b) x)
                (logDensity (betaDistr a b) x)
        , testCase "Normal(1,2) at x=0.5 vs normalDistr" $ do
            let (mu, sigma, x) = (1, 2, 0.5)
            assertCloseDensity
                "Normal"
                (logDensityDist (normalDist mu sigma) x)
                (logDensity (normalDistr mu sigma) x)
        , testCase "Gamma(shape=2,scale=3) at x=1.5 vs gammaDistr" $ do
            -- gammaDistr takes shape and scale too. A density written for a rate fails here.
            let (k, theta, x) = (2, 3, 1.5)
            assertCloseDensity
                "Gamma"
                (logDensityDist (gammaDist k theta) x)
                (logDensity (gammaDistr k theta) x)
        , testCase "Uniform(-1,2) at x=0.5 vs uniformDistr" $ do
            let (lo, hi, x) = (-1, 2, 0.5)
            assertCloseDensity
                "Uniform"
                (logDensityDist (uniformDist lo hi) x)
                (logDensity (uniformDistr lo hi) x)
        , testCase "Categorical at i=1 vs log(w_i) - logSumExp(log w)" $ do
            -- statistics has no categorical, so this one is written out.
            let ws = VU.fromList [1, 3, 6 :: Double]
                i = 1
                ref = log (ws VU.! i) - logSumExp (VU.map log ws)
            assertCloseDensity "Categorical" (logDensityDist (categoricalDist ws) i) ref
        ]

{- | An impossible value has to score @-Infinity@. @NaN@ is what an unguarded formula gives
instead, and it would spread through every sum after it without an error.
-}
assertNegInfinity :: String -> Double -> IO ()
assertNegInfinity name x =
    assertBool
        (name <> ": expected -Infinity, got " <> show x)
        (isInfinite x && x < 0 && not (isNaN x))

supportTests :: TestTree
supportTests =
    testGroup
        "values outside the support score -Infinity, not NaN"
        [ testCase "Beta(1,1) at 0 and 1" $ do
            -- Without a guard this is 0 * log 0, which is NaN.
            assertNegInfinity "Beta(1,1) at 0" (logDensityDist (betaDist 1 1) 0)
            assertNegInfinity "Beta(1,1) at 1" (logDensityDist (betaDist 1 1) 1)
        , testCase "Beta(2,2) at 0 and 1" $ do
            assertNegInfinity "Beta(2,2) at 0" (logDensityDist (betaDist 2 2) 0)
            assertNegInfinity "Beta(2,2) at 1" (logDensityDist (betaDist 2 2) 1)
        , testCase "Gamma(0.5,1) at 0 and below it" $ do
            -- With a shape under 1 the formula goes to +Infinity at 0, and log of a negative
            -- number is NaN.
            assertNegInfinity "Gamma(0.5,1) at 0" (logDensityDist (gammaDist 0.5 1.0) 0)
            assertNegInfinity "Gamma(0.5,1) at -2" (logDensityDist (gammaDist 0.5 1.0) (-2))
        , testCase "Categorical at an index that isn't there" $ do
            -- An index can come from the data, so a bad one must not crash the run.
            let ws = VU.fromList [1, 3, 6 :: Double]
            assertNegInfinity "Categorical at 3" (logDensityDist (categoricalDist ws) 3)
            assertNegInfinity "Categorical at -1" (logDensityDist (categoricalDist ws) (-1))
        ]

-- | The same numbers every run, so a pass isn't luck and a failure can be repeated.
fixedSeed :: VU.Vector Word32
fixedSeed = VU.fromList [0x6772, 0x6564, 0x656e, 0x6365]

sampleCount :: Int
sampleCount = 200000

drawSamples :: (VU.Unbox a) => Dist a -> VU.Vector a
drawSamples d = runST $ do
    g <- initialize fixedSeed
    VU.fromList <$> replicateM sampleCount (sampleDist d g)

sampleMoments :: VU.Vector Double -> (Double, Double)
sampleMoments xs = (m, v)
  where
    n = fromIntegral (VU.length xs)
    m = VU.sum xs / n
    m2 = VU.sum (VU.map (\x -> x * x) xs) / n
    v = m2 - m * m

{- | A sampler and a density can each be right for a different reading of the same
parameters, shape and rate against shape and scale for one, and pass every test they have
to themselves. So the samples are held to the mean and variance of the density's version.

The tolerances are all at least five standard errors.
-}
momentTests :: TestTree
momentTests =
    testGroup
        "samples have the mean and variance of their density"
        [ testCase "Bernoulli(0.3): mean p, var p(1-p)" $ do
            let p = 0.3
                xs = VU.map (\b -> if b then 1 else 0) (drawSamples (bernoulliDist p))
                (em, ev) = sampleMoments xs
                tmean = p
                tvar = p * (1 - p)
            assertMoment "Bernoulli mean" em tmean 0.01
            assertMoment "Bernoulli var" ev tvar 0.01
        , testCase "Beta(2,5): mean a/(a+b), var ab/((a+b)^2 (a+b+1))" $ do
            let (a, b) = (2, 5)
                (em, ev) = sampleMoments (drawSamples (betaDist a b))
                tmean = a / (a + b)
                tvar = (a * b) / ((a + b) * (a + b) * (a + b + 1))
            assertMoment "Beta mean" em tmean 0.005
            assertMoment "Beta var" ev tvar 0.005
        , testCase "Normal(1,2): mean mu, var sigma^2" $ do
            let (mu, sigma) = (1, 2)
                (em, ev) = sampleMoments (drawSamples (normalDist mu sigma))
            assertMoment "Normal mean" em mu 0.05
            assertMoment "Normal var" ev (sigma * sigma) 0.1
        , testCase "Gamma(shape=2,scale=3): mean k*theta, var k*theta^2" $ do
            let (k, theta) = (2, 3)
                (em, ev) = sampleMoments (drawSamples (gammaDist k theta))
                tmean = k * theta
                tvar = k * theta * theta
            assertMoment "Gamma mean" em tmean 0.1
            assertMoment "Gamma var" ev tvar 0.5
        , testCase "Uniform(-1,2): mean (lo+hi)/2, var (hi-lo)^2/12" $ do
            let (lo, hi) = (-1, 2)
                (em, ev) = sampleMoments (drawSamples (uniformDist lo hi))
                tmean = (lo + hi) / 2
                tvar = (hi - lo) * (hi - lo) / 12
            assertMoment "Uniform mean" em tmean 0.02
            assertMoment "Uniform var" ev tvar 0.02
        , testCase "Categorical [1,3,6]: mean and var of the index" $ do
            let ws = VU.fromList [1, 3, 6 :: Double]
                total = VU.sum ws
                ps = VU.map (/ total) ws
                idx = VU.fromList (map fromIntegral [0 .. VU.length ws - 1]) :: VU.Vector Double
                tmean = VU.sum (VU.zipWith (*) idx ps)
                tsecond = VU.sum (VU.zipWith (\i pr -> i * i * pr) idx ps)
                tvar = tsecond - tmean * tmean
                xs = VU.map fromIntegral (drawSamples (categoricalDist ws))
                (em, ev) = sampleMoments xs
            assertMoment "Categorical mean" em tmean 0.02
            assertMoment "Categorical var" ev tvar 0.02
        ]

assertMoment :: String -> Double -> Double -> Double -> IO ()
assertMoment name empirical target tol =
    assertBool
        (name <> ": empirical=" <> show empirical <> " target=" <> show target <> " tol=" <> show tol)
        (abs (empirical - target) < tol)

importanceTests :: TestTree
importanceTests =
    testGroup
        "importance sampling"
        [ testCase "normalizedLogWeights sums to 1" $ do
            let ws = VU.fromList [-2.0, 0.5, -1.0, 3.0, -0.25]
                total = VU.sum (normalizedLogWeights ws)
            assertBool ("sum of normalized weights is 1: " <> show total) (abs (total - 1) < 1e-12)
        , testCase "normalizedLogWeights of equal log-weights is uniform" $ do
            let n = 5
                ws = VU.replicate n (1.7 :: Double)
                normed = normalizedLogWeights ws
                expected = 1 / fromIntegral n
            assertBool
                ("each equal weight is 1/n: " <> show (VU.toList normed))
                (VU.all (\w -> abs (w - expected) < 1e-12) normed)
        , testCase "posteriorMean of a constant is that constant" $ do
            -- A mean that forgot to normalize the weights fails here.
            let samples = V.fromList [(0.2, -1.0), (0.8, 2.0), (0.5, 0.3)] :: V.Vector (Double, Double)
                est = posteriorMean samples (const 4.0)
            assertBool ("constant expectation is 4: " <> show est) (abs (est - 4.0) < 1e-12)
        , testCase "a model that observes nothing gives back its prior" $ do
            let (a, b) = (2, 5)
                n = 50000
                priorOnly = sample (betaDist a b)
                samples = runST $ do
                    g <- initialize fixedSeed
                    importanceSamples n priorOnly g
                est = posteriorMean samples id
                target = a / (a + b)
                tol = 0.01
            assertBool
                ("prior mean estimate " <> show est <> " near " <> show target <> " (tol " <> show tol <> ")")
                (abs (est - target) < tol)
        ]

{- | Seven heads and three tails on top of a Beta(2, 2) prior is exactly Beta(9, 5). The
variance is checked as well as the mean, since a sampler that ignored its weights can land
near a mean but keeps the spread of the prior, 0.05 where the answer is 0.015.
-}
conjugateTests :: TestTree
conjugateTests =
    testGroup
        "importance sampling against the exact Beta posterior"
        [ testCase "coin model matches Beta(a+h, b+t) in mean and variance" $ do
            let
                (a, b) = (2, 2) :: (Double, Double)
                heads = 7 :: Int
                tails = 3 :: Int
                flips = replicate heads True ++ replicate tails False
                a' = a + fromIntegral heads
                b' = b + fromIntegral tails
                analyticMean = a' / (a' + b')
                analyticVar = (a' * b') / ((a' + b') * (a' + b') * (a' + b' + 1))
                -- The formulas above, checked by someone else.
                refDist = betaDistr a' b'
                n = 200000
                samples = runST $ do
                    g <- initialize fixedSeed
                    importanceSamples n (coinModel a b flips) g
                estMean = posteriorMean samples id
                estSecond = posteriorMean samples (\x -> x * x)
                estVar = estSecond - estMean * estMean
                meanTol = 0.01
                varTol = 0.005
            assertBool
                ("analytic mean matches betaDistr: " <> show analyticMean <> " vs " <> show (mean refDist))
                (abs (analyticMean - mean refDist) < 1e-9)
            assertBool
                ("analytic variance matches betaDistr: " <> show analyticVar <> " vs " <> show (variance refDist))
                (abs (analyticVar - variance refDist) < 1e-9)
            assertBool
                ("posterior mean " <> show estMean <> " near analytic " <> show analyticMean <> " (tol " <> show meanTol <> ")")
                (abs (estMean - analyticMean) < meanTol)
            assertBool
                ("posterior variance " <> show estVar <> " near analytic " <> show analyticVar <> " (tol " <> show varTol <> ")")
                (abs (estVar - analyticVar) < varTol)
        ]

{- | Metropolis changes a choice by its address, so the same model has to hand out the same
addresses every time it runs.
-}
mhTraceTests :: TestTree
mhTraceTests =
    testGroup
        "trace addresses"
        [ testCase "coin model trace addresses are [0] on two runs with the same flips" $ do
            let flips = replicate 7 True ++ replicate 3 False
                addrs1 = runST $ do
                    g <- initialize fixedSeed
                    (_, t) <- traceModel (coinModel 2 2 flips) g
                    pure (traceAddresses t)
                addrs2 = runST $ do
                    g <- initialize fixedSeed
                    (_, t) <- traceModel (coinModel 2 2 flips) g
                    pure (traceAddresses t)
            assertBool ("run 1 addresses are [0]: " <> show addrs1) (addrs1 == [0])
            assertBool ("run 2 addresses are [0]: " <> show addrs2) (addrs2 == [0])
            assertBool
                ("the two runs agree on addresses: " <> show addrs1 <> " vs " <> show addrs2)
                (addrs1 == addrs2)
        ]

{- | A target small enough to work out by hand. The prior is @[3, 2, 1]@ and the likelihood
@[1, 3, 6]@, so the chain should spend its time as @[3, 6, 6] / 15@.

The prior is uneven on purpose. Proposals come from the prior, so with an even one the
Hastings correction cancels and a chain that forgot it would still pass. With this one it
ends up near @[0.33, 0.44, 0.22]@.
-}
mhDetailedBalanceTests :: TestTree
mhDetailedBalanceTests =
    testGroup
        "Metropolis on a target worked out by hand"
        [ testCase "the chain spends [0.2,0.4,0.4] of its time at each value" $ do
            let
                priorWs = VU.fromList [3, 2, 1 :: Double]
                likWs = VU.fromList [1, 3, 6 :: Double]
                unnormalized = VU.zipWith (*) priorWs likWs
                total = VU.sum unnormalized
                stationary = map (/ total) (VU.toList unnormalized)
                target = do
                    i <- sample (categoricalDist priorWs)
                    observe (logDensityDist (categoricalDist likWs) i)
                    pure i
                n = 200000
                burn = 20000
                (chain, rate) = runST $ do
                    g <- initialize fixedSeed
                    mhChain n target g
                kept = V.drop burn chain
                keptN = fromIntegral (V.length kept) :: Double
                empirical =
                    [ fromIntegral (V.length (V.filter (== j) kept)) / keptN
                    | j <- [0 .. VU.length priorWs - 1]
                    ]
                -- About five standard errors if only one step in ten is new information.
                tol = 0.02
            assertBool
                ("acceptance rate strictly in (0,1): " <> show rate)
                (rate > 0 && rate < 1)
            mapM_
                ( \(j, e, s) ->
                    assertBool
                        ("index " <> show j <> " empirical " <> show e <> " near stationary " <> show s <> " (tol " <> show tol <> ")")
                        (abs (e - s) < tol)
                )
                (zip3 [0 :: Int ..] empirical stationary)
        ]

-- | The same Beta(9, 5) as 'conjugateTests'. A chain that never moves, or always does, fails.
mhConjugateTests :: TestTree
mhConjugateTests =
    testGroup
        "Metropolis against the exact Beta posterior"
        [ testCase "coin model matches Beta(a+h, b+t) in mean and variance" $ do
            let
                (a, b) = (2, 2) :: (Double, Double)
                heads = 7 :: Int
                tails = 3 :: Int
                flips = replicate heads True ++ replicate tails False
                a' = a + fromIntegral heads
                b' = b + fromIntegral tails
                analyticMean = a' / (a' + b')
                analyticVar = (a' * b') / ((a' + b') * (a' + b') * (a' + b' + 1))
                refDist = betaDistr a' b'
                n = 200000
                burn = 20000
                (chain, rate) = runST $ do
                    g <- initialize fixedSeed
                    mhChain n (coinModel a b flips) g
                kept = V.drop burn chain
                keptN = fromIntegral (V.length kept) :: Double
                estMean = V.sum kept / keptN
                estSecond = V.sum (V.map (\x -> x * x) kept) / keptN
                estVar = estSecond - estMean * estMean
                -- Looser than for importance sampling, since each step depends on the last.
                meanTol = 0.02
                varTol = 0.005
            assertBool
                ("analytic mean matches betaDistr: " <> show analyticMean <> " vs " <> show (mean refDist))
                (abs (analyticMean - mean refDist) < 1e-9)
            assertBool
                ("analytic variance matches betaDistr: " <> show analyticVar <> " vs " <> show (variance refDist))
                (abs (analyticVar - variance refDist) < 1e-9)
            assertBool
                ("acceptance rate strictly in (0,1): " <> show rate)
                (rate > 0 && rate < 1)
            assertBool
                ("MH posterior mean " <> show estMean <> " near analytic " <> show analyticMean <> " (tol " <> show meanTol <> ")")
                (abs (estMean - analyticMean) < meanTol)
            assertBool
                ("MH posterior variance " <> show estVar <> " near analytic " <> show analyticVar <> " (tol " <> show varTol <> ")")
                (abs (estVar - analyticVar) < varTol)
        ]

-- | A line through the origin, @y = w * x@, with points near a slope of 2.
regMu0, regSigma0, regSigmaL :: Double
regMu0 = 0.0
regSigma0 = 3.0
regSigmaL = 1.0

regPoints :: [(Double, Double)]
regPoints = [(1.0, 2.1), (2.0, 3.9), (3.0, 6.2), (4.0, 7.8), (5.0, 10.3)]

{- | The exact mean and variance of the slope. A Normal prior and Normal noise give a Normal
answer, whose precision is the sum of theirs.
-}
regPosterior :: (Double, Double)
regPosterior = (muN, varN)
  where
    sx2 = sum [x * x | (x, _) <- regPoints]
    sxy = sum [x * y | (x, y) <- regPoints]
    priorPrec = 1 / (regSigma0 * regSigma0)
    tauN = priorPrec + sx2 / (regSigmaL * regSigmaL)
    varN = 1 / tauN
    muN = varN * (regMu0 * priorPrec + sxy / (regSigmaL * regSigmaL))

-- | Without its weights the sampler would keep the prior's variance, 9 where the answer is 0.018.
normalNormalTests :: TestTree
normalNormalTests =
    testGroup
        "importance sampling against the exact slope"
        [ testCase "regression matches the exact Normal posterior in mean and variance" $ do
            let
                (analyticMean, analyticVar) = regPosterior
                analyticSd = sqrt analyticVar
                refDist = normalDistr analyticMean analyticSd
                n = 200000
                samples = runST $ do
                    g <- initialize fixedSeed
                    importanceSamples n (linearRegression regMu0 regSigma0 regSigmaL regPoints) g
                estMean = posteriorMean samples id
                estSecond = posteriorMean samples (\w -> w * w)
                estVar = estSecond - estMean * estMean
                -- About one sample in twenty counts, which puts this at seven standard errors.
                meanTol = 0.01
                varTol = 0.005
            assertBool
                ("analytic mean matches normalDistr: " <> show analyticMean <> " vs " <> show (mean refDist))
                (abs (analyticMean - mean refDist) < 1e-9)
            assertBool
                ("analytic variance matches normalDistr: " <> show analyticVar <> " vs " <> show (variance refDist))
                (abs (analyticVar - variance refDist) < 1e-9)
            assertBool
                ("posterior mean " <> show estMean <> " near analytic " <> show analyticMean <> " (tol " <> show meanTol <> ")")
                (abs (estMean - analyticMean) < meanTol)
            assertBool
                ("posterior variance " <> show estVar <> " near analytic " <> show analyticVar <> " (tol " <> show varTol <> ")")
                (abs (estVar - analyticVar) < varTol)
        ]

crossSeeds :: [VU.Vector Word32]
crossSeeds =
    [ fixedSeed
    , VU.fromList [0x1234, 0x5678, 0x9abc, 0xdef0]
    , VU.fromList [0x0f1e, 0x2d3c, 0x4b5a, 0x6978]
    ]

-- | One seed can be lucky. Three in a row, by both methods, is harder.
crossSeedRegressionTests :: TestTree
crossSeedRegressionTests =
    testGroup
        "the slope comes out the same from three seeds"
        [ testCase "importance sampling" $ do
            let
                (analyticMean, _) = regPosterior
                model = linearRegression regMu0 regSigma0 regSigmaL regPoints
                n = 200000
                perSeed =
                    [ runST $ do
                        g <- initialize seed
                        samples <- importanceSamples n model g
                        pure (posteriorMean samples id)
                    | seed <- crossSeeds
                    ]
                spread = maximum perSeed - minimum perSeed
                spreadTol = 0.01
                meanTol = 0.01
            assertBool
                ("importance cross-seed spread " <> show spread <> " within " <> show spreadTol <> " (estimates " <> show perSeed <> ")")
                (spread < spreadTol)
            mapM_
                ( \est ->
                    assertBool
                        ("importance per-seed mean " <> show est <> " near analytic " <> show analyticMean <> " (tol " <> show meanTol <> ")")
                        (abs (est - analyticMean) < meanTol)
                )
                perSeed
        , testCase "Metropolis" $ do
            let
                (analyticMean, _) = regPosterior
                model = linearRegression regMu0 regSigma0 regSigmaL regPoints
                n = 200000
                burn = 20000
                perSeed =
                    [ runST $ do
                        g <- initialize seed
                        (chain, rate) <- mhChain n model g
                        let kept = V.drop burn chain
                            m = V.sum kept / fromIntegral (V.length kept)
                        pure (m, rate)
                    | seed <- crossSeeds
                    ]
                means = map fst perSeed
                rates = map snd perSeed
                spread = maximum means - minimum means
                -- Fewer than one proposal in twenty is accepted here, so these are looser.
                spreadTol = 0.02
                meanTol = 0.02
            mapM_
                ( \rate ->
                    assertBool
                        ("MH acceptance rate strictly in (0,1): " <> show rate)
                        (rate > 0 && rate < 1)
                )
                rates
            assertBool
                ("MH cross-seed spread " <> show spread <> " within " <> show spreadTol <> " (means " <> show means <> ")")
                (spread < spreadTol)
            mapM_
                ( \m ->
                    assertBool
                        ("MH per-seed mean " <> show m <> " near analytic " <> show analyticMean <> " (tol " <> show meanTol <> ")")
                        (abs (m - analyticMean) < meanTol)
                )
                means
        ]

-- | Something hidden at 3, read badly. Both sets of readings average exactly 3.
plantedTheta, locMu0, locSigma0, locSigma :: Double
plantedTheta = 3.0
locMu0 = 0.0
locSigma0 = 5.0
locSigma = 1.0

fewReadings :: [Double]
fewReadings = [3.6, 2.4, 3.2, 2.8, 3.5, 2.5]

manyReadings :: [Double]
manyReadings =
    [ 3.6
    , 2.4
    , 3.2
    , 2.8
    , 3.5
    , 2.5
    , 3.7
    , 2.3
    , 3.1
    , 2.9
    , 3.4
    , 2.6
    , 3.8
    , 2.2
    , 3.3
    , 2.7
    , 3.9
    , 2.1
    , 3.05
    , 2.95
    , 3.45
    , 2.55
    , 3.15
    , 2.85
    ]

{- | Checking only the mean would miss a model that finds the position but doesn't get any
surer of it when there are more readings.
-}
localizationRecoveryTests :: TestTree
localizationRecoveryTests =
    testGroup
        "finding a hidden position"
        [ testCase "the estimate lands on it" $ do
            let
                n = 200000
                samples = runST $ do
                    g <- initialize fixedSeed
                    importanceSamples n (localize locMu0 locSigma0 locSigma fewReadings) g
                estMean = posteriorMean samples id
                -- About eight standard errors. With a wrong likelihood it stays near 0.
                meanTol = 0.05
            assertBool
                ("localization posterior mean " <> show estMean <> " near planted " <> show plantedTheta <> " (tol " <> show meanTol <> ")")
                (abs (estMean - plantedTheta) < meanTol)
        , testCase "more readings make it surer" $ do
            let
                n = 200000
                varianceAt readings = runST $ do
                    g <- initialize fixedSeed
                    samples <- importanceSamples n (localize locMu0 locSigma0 locSigma readings) g
                    let m = posteriorMean samples id
                        second = posteriorMean samples (\x -> x * x)
                    pure (second - m * m)
                varFew = varianceAt fewReadings
                varMany = varianceAt manyReadings
            assertBool
                ("posterior variance at " <> show (length manyReadings) <> " readings " <> show varMany <> " strictly less than at " <> show (length fewReadings) <> " readings " <> show varFew)
                (varMany < varFew)
        ]

{- | One step of the scalar Kalman filter (1960), which is exact for a random walk with
Normal steps of variance @q@ read with Normal noise of variance @r@.

    predict:  p' = p + q
    update:   k = p' / (p' + r),  m <- m + k (y - m),  p <- (1 - k) p'
-}
kalmanStep :: Double -> Double -> (Double, Double) -> Double -> (Double, Double)
kalmanStep q r (m, p) y = (mNew, pNew)
  where
    pPredict = p + q
    gain = pPredict / (pPredict + r)
    mNew = m + gain * (y - m)
    pNew = (1 - gain) * pPredict

-- | The exact mean and variance after each reading.
kalmanFilter :: Double -> Double -> (Double, Double) -> [Double] -> [(Double, Double)]
kalmanFilter q r prior = drop 1 . scanl (kalmanStep q r) prior

-- | Variances for the step and the reading, and where the walk starts.
kq, kr, km0, kp0 :: Double
kq = 0.5
kr = 1.0
km0 = 0.0
kp0 = 1.0

kalmanObservations :: [Double]
kalmanObservations = [0.8, 1.6, 2.1, 1.9, 3.0, 2.7, 3.4]

kalmanModel :: StateSpace Double
kalmanModel =
    StateSpace
        { ssInit = normalDist km0 (sqrt kp0)
        , ssTransition = \x -> normalDist x (sqrt kq)
        , ssLogLik = \x y -> logDensityDist (normalDist x (sqrt kr)) y
        }

smcSanityTests :: TestTree
smcSanityTests =
    testGroup
        "particle filter"
        [ testCase "effective sample size drops when one particle has the weight, and it survives" $ do
            let
                count = 1000 :: Int
                n = fromIntegral count :: Double
                equalLogWeights = VU.replicate count 0
                essEqual = effectiveSampleSize equalLogWeights
                concentratedLogWeights =
                    VU.generate count (\i -> if i == 0 then 0 else -20)
                essConcentrated = effectiveSampleSize concentratedLogWeights
                survivors = runST $ do
                    g <- initialize fixedSeed
                    systematicResample count concentratedLogWeights g
            assertBool
                ("equal-weight ESS " <> show essEqual <> " is N = " <> show n)
                (abs (essEqual - n) < 1e-6)
            assertBool
                ("concentrated ESS " <> show essConcentrated <> " is near 1 and far below N = " <> show n)
                (essConcentrated < 1.001 && essConcentrated < n / 100)
            assertBool
                "every survivor is a copy of the particle with the weight"
                (survivors == VU.replicate count 0)
        , testCase "resampling doesn't shift the mean" $ do
            let
                -- The values are in order. Systematic resampling walks along them with evenly
                -- spaced teeth, so weights that repeat in step with the teeth would shift the
                -- mean even in a correct one.
                count = 20000 :: Int
                gridValue i = -4 + 8 * fromIntegral i / fromIntegral (count - 1)
                values = VU.generate count gridValue :: VU.Vector Double
                profileMu = 0.7 :: Double
                profileS = 1.3 :: Double
                logWeights =
                    VU.map (\v -> negate ((v - profileMu) * (v - profileMu)) / (2 * profileS * profileS)) values
                normalized = normalizedLogWeights logWeights
                weightedMeanBefore = VU.sum (VU.zipWith (*) normalized values)
                plainMeanAfter = runST $ do
                    g <- initialize fixedSeed
                    ancestors <- systematicResample count logWeights g
                    let resampled = VU.backpermute values ancestors
                    pure (VU.sum resampled / fromIntegral (VU.length resampled))
                tol = 0.05
            assertBool
                ("plain mean after resample " <> show plainMeanAfter <> " near weighted mean before " <> show weightedMeanBefore <> " (tol " <> show tol <> ")")
                (abs (plainMeanAfter - weightedMeanBefore) < tol)
        , testCase "resampling takes one pass over the particles" $ do
            -- One pass takes milliseconds. Starting over for each particle takes longer than this.
            let count = 400000 :: Int
            survivors <-
                timeout (5 * 1000000) $ do
                    g <- initialize fixedSeed
                    ancestors <- systematicResample count (VU.replicate count 0) g
                    pure $! VU.sum ancestors
            -- Equal weights, so every particle survives exactly once.
            survivors @?= Just (count * (count - 1) `div` 2)
        , testCase "mean and variance match the exact Kalman filter at every step" $ do
            let
                count = 200000 :: Int
                threshold = 0.5 :: Double
                kalman = kalmanFilter kq kr (km0, kp0) kalmanObservations
                steps = runST $ do
                    g <- initialize fixedSeed
                    V.toList <$> particleFilter count threshold kalmanModel kalmanObservations g
                paired = zip steps kalman
                -- About fifteen standard errors. A filter that drops the weights, or never
                -- redraws its particles, drifts much further than this.
                meanTol = 0.05
                varTol = 0.05
            mapM_
                ( \(fs, (km, kp)) -> do
                    assertBool
                        ("filtering mean " <> show (fsMean fs) <> " near Kalman mean " <> show km <> " (tol " <> show meanTol <> ")")
                        (abs (fsMean fs - km) < meanTol)
                    assertBool
                        ("filtering variance " <> show (fsVariance fs) <> " near Kalman variance " <> show kp <> " (tol " <> show varTol <> ")")
                        (abs (fsVariance fs - kp) < varTol)
                )
                paired
        ]

-- | The walk, its noise and the filter each get their own random numbers.
trackTrajectorySeed, trackObservationSeed, trackFilterSeed :: VU.Vector Word32
trackTrajectorySeed = fixedSeed
trackObservationSeed = VU.fromList [0x7472, 0x6163, 0x6b6f, 0x6273]
trackFilterSeed = VU.fromList [0x7466, 0x696c, 0x7465, 0x7273]

{- | The filter only sees the readings, so it can't land on the target exactly. Once it
settles, the exact answer has a standard deviation of 0.67, which makes its average miss
about 0.53. A filter that ignored the readings would wander off past the 1.2 allowed here.
-}
trackingRecoveryTests :: TestTree
trackingRecoveryTests =
    testGroup
        "following a moving target"
        [ testCase "the estimate stays near the target and ends near it" $ do
            let
                steps = 40
                trueStates = trueTrajectory trackTrajectorySeed steps
                observations = trajectoryObservations trackObservationSeed trueStates
                count = 5000 :: Int
                threshold = 0.5 :: Double
                filterMeans = runST $ do
                    g <- initialize trackFilterSeed
                    fmap (map fsMean . V.toList) (particleFilter count threshold trackingModel observations g)
                errors = zipWith (\est true -> abs (est - true)) filterMeans trueStates
                meanAbsError = sum errors / fromIntegral (length errors)
                finalError = abs (last filterMeans - last trueStates)
                meanErrTol = 1.2
                finalErrTol = 2.0
            assertBool
                ("mean absolute tracking error " <> show meanAbsError <> " within " <> show meanErrTol <> " (obs noise " <> show trackR <> ")")
                (meanAbsError < meanErrTol)
            assertBool
                ("final estimate " <> show (last filterMeans) <> " near final true state " <> show (last trueStates) <> " (tol " <> show finalErrTol <> ")")
                (finalError < finalErrTol)
        ]

-- | Three groups of five numbers, each averaging exactly the middle it was made around.
plantedMeans :: [Double]
plantedMeans = [-6.0, 0.0, 5.0]

mixWeights :: [Double]
mixWeights = [1.0, 1.0, 1.0]

mixSigma :: Double
mixSigma = 0.7

mixMu0, mixSigma0 :: Double
mixMu0 = 0.0
mixSigma0 = 10.0

mixturePoints :: [Double]
mixturePoints =
    [-6.5, -5.5, -6.3, -5.7, -6.0]
        ++ [-0.5, 0.5, -0.3, 0.3, 0.0]
        ++ [4.6, 5.4, 4.7, 5.3, 5.0]

{- | Nothing in the model says which middle belongs to which group, so every sample's
middles are sorted before they're averaged. Without the sort all three averages come out
near the middle of everything, about -0.33.
-}
mixtureRecoveryTests :: TestTree
mixtureRecoveryTests =
    testGroup
        "finding the middles of three groups"
        [ testCase "each one is found, lowest first" $ do
            let
                k = length plantedMeans
                n = 200000
                samples = runST $ do
                    g <- initialize fixedSeed
                    importanceSamples n (gaussianMixtureCollapsed mixMu0 mixSigma0 mixWeights mixSigma mixturePoints) g
                recovered = [posteriorMean samples (\ms -> sort ms !! j) | j <- [0 .. k - 1]]
                plantedSorted = sort plantedMeans
                -- About one posterior standard deviation. Without weights the outer middles
                -- would be off by several times this.
                tol = 0.3
            mapM_
                ( \(rec, planted) ->
                    assertBool
                        ("recovered cluster mean " <> show rec <> " near planted " <> show planted <> " (sorted, tol " <> show tol <> ")")
                        (abs (rec - planted) < tol)
                )
                (zip recovered plantedSorted)
        ]

demoTests :: TestTree
demoTests =
    testGroup
        "runs for the web pages"
        [ testCase "only the first frame of a chain is far from the answer" $ do
            -- The prior is centred on 0 and the readings are near 8. A chain that started over
            -- for every frame would walk in from the prior forty times.
            let readings = [8 + offset | offset <- [-0.6, 0.6, -0.2, 0.2, 0], _ <- [1 .. 12 :: Int]]
            frames <- framesOf (RunRequest MH (Localization readings) 20000)
            let farthest = map (maximum . map (abs . subtract 8) . frameDraws) frames
            assertBool ("the first frame starts out at the prior: " <> show (head farthest)) (head farthest > 1)
            assertBool ("the rest stay near 8: " <> show (tail farthest)) (all (< 1) (tail farthest))
        , testCase "a run ends on the number of samples it was asked for" $ do
            frames <- framesOf (RunRequest Importance (Coin [True, False]) 1234)
            frameSamples (last frames) @?= 1234
        ]

framesOf :: RunRequest -> IO [Frame]
framesOf request = do
    frames <- newIORef []
    g <- initialize fixedSeed
    runDemo request g (\frame -> modifyIORef' frames (frame :))
    reverse <$> readIORef frames

-- | The page's half of this is written by hand in TypeScript, so the text is spelled out here.
wireTests :: TestTree
wireTests =
    testGroup
        "JSON"
        [ testCase "the engine reads what the page sends" $
            mapM_
                ( \(text, dataset) ->
                    decode (L.pack ("{\"method\":\"MH\",\"dataset\":{" <> text <> "},\"samples\":2000}"))
                        @?= Just (RunRequest MH dataset 2000)
                )
                [ ("\"tag\":\"Coin\",\"flips\":[true,false]", Coin [True, False])
                , ("\"tag\":\"Regression\",\"points\":[[1,2.1],[2,3.9]]", Regression [(1, 2.1), (2, 3.9)])
                , ("\"tag\":\"Localization\",\"readings\":[1.1,0.9]", Localization [1.1, 0.9])
                , ("\"tag\":\"Tracking\",\"observations\":[1,1.2]", Tracking [1, 1.2])
                , ("\"tag\":\"Mixture\",\"mixturePoints\":[-6.1,0.2]", Mixture [-6.1, 0.2])
                ]
        , testCase "the page can read what the engine sends" $ do
            let frame =
                    Frame
                        { frameSamples = 500
                        , frameMeans = [0.5]
                        , frameSds = [0.125]
                        , frameEffectiveSampleSize = Just 250
                        , frameAcceptanceRate = Nothing
                        , frameDraws = [0.25, 0.75]
                        }
                expected =
                    "{\"samples\":500,\"means\":[0.5],\"sds\":[0.125],\"effectiveSampleSize\":250,\
                    \\"acceptanceRate\":null,\"draws\":[0.25,0.75]}"
            (decode (encode frame) :: Maybe Value) @?= decode (L.pack expected)
        ]

requestValidationTests :: TestTree
requestValidationTests =
    testGroup
        "requests that would never finish are turned down"
        [ testCase "an ordinary request goes through unchanged" $
            accepted (ask (Coin [True, False, True]) 2000)
        , testCase "exactly the most samples is fine" $
            accepted (ask (Coin [True]) maxSamples)
        , testCase "one more than that isn't" $
            ask (Coin [True]) (maxSamples + 1) `refusedWith` SamplesTooLarge (maxSamples + 1)
        , testCase "no samples" $
            ask (Coin [True, False]) 0 `refusedWith` NonPositiveSamples 0
        , testCase "one data point too many" $ do
            let len = maxDatasetLength + 1
            ask (Regression (replicate len (1.0, 2.0))) 1000 `refusedWith` DatasetTooLong len
        , testCase "tracking needs something to track" $ do
            ask (Tracking []) 20000 `refusedWith` EmptyTrackingObservations
            accepted (ask (Tracking [1.0, 1.2, 0.9]) 20000)
        ]
  where
    ask = RunRequest Importance
    accepted request = validateRunRequest request @?= Right request
    refusedWith request problem = validateRunRequest request @?= Left problem

engineTests :: TestTree
engineTests =
    testGroup
        "engine"
        [ testCase "readers who leave early don't use it up" $
            testWithApplication engine $ \port -> do
                -- It works on eight runs at once, so ten that never ended would stop it.
                replicateM_ 10 (withRun port (`recv` 1))
                answer <- timeout (20 * 1000000) (withRun port readToEnd)
                case answer of
                    Nothing -> assertFailure "the next run never finished"
                    Just text -> assertBool "the next run got to its last sample" (C.pack "\"samples\":20000" `B.isInfixOf` text)
        ]

-- | Start a run the way a browser does, and hang up once @use@ is done.
withRun :: Port -> (Socket -> IO a) -> IO a
withRun port use = bracket (socket AF_INET Stream defaultProtocol) close $ \connection -> do
    connect connection (SockAddrInet (fromIntegral port) (tupleToHostAddress (127, 0, 0, 1)))
    let run = "{\"method\":\"MH\",\"dataset\":{\"tag\":\"Coin\",\"flips\":[true]},\"samples\":20000}"
        headers = ["POST /run HTTP/1.1", "Host: engine", "Connection: close", "Content-Length: " <> show (length run), "", run]
    sendAll connection (C.pack (foldr1 (\line rest -> line <> "\r\n" <> rest) headers))
    use connection

readToEnd :: Socket -> IO B.ByteString
readToEnd connection = do
    piece <- recv connection 4096
    if B.null piece then pure piece else (piece <>) <$> readToEnd connection

-- | The version that normalizes the weights once has to agree with the one that does it twice.
posteriorMomentTests :: TestTree
posteriorMomentTests =
    testGroup
        "posteriorMeanVariance"
        [ testCase "agrees with two separate posteriorMeans" $ do
            let samples =
                    V.fromList
                        [ (1.0, -0.5)
                        , (2.0, 0.7)
                        , (3.0, -1.2)
                        , (4.0, 0.1)
                        , (5.0, 1.3)
                        ] ::
                        V.Vector (Double, Double)
                (fusedMean, fusedVar) = posteriorMeanVariance samples id
                refMean = posteriorMean samples id
                refSecond = posteriorMean samples (\x -> x * x)
                refVar = refSecond - refMean * refMean
            assertBool
                ("fused mean " <> show fusedMean <> " matches separate " <> show refMean)
                (abs (fusedMean - refMean) < 1e-12)
            assertBool
                ("fused variance " <> show fusedVar <> " matches separate " <> show refVar)
                (abs (fusedVar - refVar) < 1e-12)
            assertBool
                ("fused variance is non-negative: " <> show fusedVar)
                (fusedVar >= 0)
        ]

trackingTotalityTests :: TestTree
trackingTotalityTests =
    testGroup
        "the shortest tracking run"
        [ testCase "one reading gives one step, with every particle weighted" $ do
            let
                count = 256 :: Int
                threshold = 0.5 :: Double
                observations = [1.0]
                cloud = runST $ do
                    g <- initialize fixedSeed
                    particleCloud count threshold trackingModel observations g
            assertBool
                ("one observation yields one cloud step, got " <> show (V.length cloud))
                (V.length cloud == 1)
            let step = V.head cloud
                states = csStates step
                weights = csWeights step
            assertBool
                ("the step carries all " <> show count <> " particles, got " <> show (VU.length states))
                (VU.length states == count)
            assertBool
                ("states and weights are aligned, got " <> show (VU.length states) <> " vs " <> show (VU.length weights))
                (VU.length states == VU.length weights)
            assertBool
                ("the step's normalized weights sum to 1: " <> show (VU.sum weights))
                (abs (VU.sum weights - 1) < 1e-9)
        ]
