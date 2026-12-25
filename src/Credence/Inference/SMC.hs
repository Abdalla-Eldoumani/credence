{-# LANGUAGE BangPatterns #-}

{- | A particle filter, for something hidden that moves and is read badly at every step.

It keeps a crowd of guesses. At each reading every guess moves the way the model says it
could, then counts for more or less depending on how well it explains the reading. Once
too few guesses hold most of the weight, the crowd is redrawn from the good ones.

The scheme is the standard one in Doucet and Johansen, "A Tutorial on Particle Filtering
and Smoothing: Fifteen Years Later" (2009).
-}
module Credence.Inference.SMC (
    StateSpace (..),
    FilterStep (..),
    CloudStep (..),
    Population,
    startPopulation,
    filterStep,
    particleFilter,
    particleCloud,
    effectiveSampleSize,
    systematicResample,
) where

import Credence.Distribution (Dist, sampleDist)
import Credence.Inference.Importance (normalizedLogWeights)
import Data.Traversable (mapAccumM)
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as VU
import System.Random.Stateful (StatefulGen, uniformRM)

-- | A model of a hidden state that changes over time, with one noisy reading per step.
data StateSpace s = StateSpace
    { ssInit :: Dist s
    -- ^ Where the state might start.
    , ssTransition :: s -> Dist s
    -- ^ Where it might go next, given where it is.
    , ssLogLik :: s -> Double -> Double
    -- ^ The log-likelihood of a reading, given where the state is.
    }

-- | The answer after one reading.
data FilterStep = FilterStep
    { fsMean :: !Double
    , fsVariance :: !Double
    , fsEss :: !Double
    -- ^ Effective sample size before any redraw, so it shows how thin the crowd got.
    }
    deriving (Eq, Show)

-- | The answer after one reading, with the weighted crowd it was read off.
data CloudStep = CloudStep
    { csStep :: !FilterStep
    , csStates :: !(VU.Vector Double)
    , csWeights :: !(VU.Vector Double)
    -- ^ Normalized, one per state.
    }
    deriving (Eq, Show)

{- | How many equally weighted particles the weighted ones are worth. That's all of them when
the weights are equal, and one when a single particle holds everything.
-}
effectiveSampleSize :: VU.Vector Double -> Double
effectiveSampleSize logWeights =
    1 / VU.sum (VU.map (\w -> w * w) (normalizedLogWeights logWeights))

{- | Draw @count@ indices in proportion to the weights, using a single random number.

The number places a comb of @count@ evenly spaced teeth along the running total of the
weights, and each tooth picks the particle it lands on. A particle with a tenth of the
weight gets a tenth of the teeth, give or take one.
-}
systematicResample :: (StatefulGen g m) => Int -> VU.Vector Double -> g -> m (VU.Vector Int)
systematicResample count logWeights gen = do
    offset <- uniformRM (0, 1 / n) gen
    pure (VU.unfoldrExactN count (tooth offset) (0, 0 :: Int))
  where
    n = fromIntegral count
    cumulative = VU.scanl1' (+) (normalizedLogWeights logWeights)
    lastIndex = VU.length cumulative - 1
    -- The teeth only move right, so each search starts where the last one stopped.
    tooth offset (!from, !k) =
        let i = reach from (offset + fromIntegral k / n)
         in (i, (i, k + 1))
    -- Rounding can leave the total a hair under 1, so the last particle catches the rest.
    reach !i position
        | i >= lastIndex || position <= cumulative VU.! i = i
        | otherwise = reach (i + 1) position

-- | The crowd between two readings, as particles and their log-weights.
type Population s = (V.Vector s, VU.Vector Double)

-- | A crowd of @count@ particles drawn from where the model says the state might start.
startPopulation :: (StatefulGen g m) => Int -> StateSpace s -> g -> m (Population s)
startPopulation count ss gen = do
    states <- V.replicateM count (sampleDist (ssInit ss) gen)
    pure (states, VU.replicate count 0)

{- | Fold in one reading. The crowd is redrawn when its effective size falls below
@threshold@, a fraction of the whole.
-}
filterStep ::
    (Real s, StatefulGen g m) =>
    Double ->
    StateSpace s ->
    Population s ->
    Double ->
    g ->
    m (Population s, CloudStep)
filterStep threshold ss (states, logWeights) reading gen = do
    moved <- V.mapM (\s -> sampleDist (ssTransition ss s) gen) states
    let count = V.length moved
        reweighted = VU.imap (\i w -> w + ssLogLik ss (moved V.! i) reading) logWeights
        weights = normalizedLogWeights reweighted
        values = VU.convert (V.map realToFrac moved)
        mean = VU.sum (VU.zipWith (*) weights values)
        second = VU.sum (VU.zipWith (\w x -> w * x * x) weights values)
        ess = effectiveSampleSize reweighted
        -- Read off before any redraw, which would only add noise to it.
        step =
            CloudStep
                { csStep = FilterStep{fsMean = mean, fsVariance = second - mean * mean, fsEss = ess}
                , csStates = values
                , csWeights = weights
                }
    if ess < threshold * fromIntegral count
        then do
            survivors <- systematicResample count reweighted gen
            pure ((V.backpermute moved (VU.convert survivors), VU.replicate count 0), step)
        else pure ((moved, reweighted), step)

-- | Run the filter over a list of readings, keeping the crowd at each one.
particleCloud ::
    (Real s, StatefulGen g m) =>
    -- | How many particles.
    Int ->
    -- | When to redraw, as a fraction of them. A half is the usual choice.
    Double ->
    StateSpace s ->
    [Double] ->
    g ->
    m (V.Vector CloudStep)
particleCloud count threshold ss readings gen = do
    start <- startPopulation count ss gen
    V.fromList . snd <$> mapAccumM (\crowd y -> filterStep threshold ss crowd y gen) start readings

-- | 'particleCloud' without the crowds.
particleFilter ::
    (Real s, StatefulGen g m) =>
    Int -> Double -> StateSpace s -> [Double] -> g -> m (V.Vector FilterStep)
particleFilter count threshold ss readings gen =
    V.map csStep <$> particleCloud count threshold ss readings gen
