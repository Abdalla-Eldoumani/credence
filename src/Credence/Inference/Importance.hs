{-# LANGUAGE BangPatterns #-}

{- | Importance sampling runs the model forward many times, drawing every unknown from its
prior, and weighs each run by how well it explains the data.

It asks nothing of the model except that it runs, so it works on any of them, including one
whose later choices depend on its earlier ones. The samples come from the prior, so they
mean nothing without their weights.
-}
module Credence.Inference.Importance (
    importanceSamples,
    normalizedLogWeights,
    posteriorMean,
    posteriorMeanVariance,
) where

import Credence (logSumExp)
import Credence.Distribution (sampleDist)
import Credence.Model (Model (..))
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as VU
import System.Random.Stateful (StatefulGen)

-- | One forward run, as the value the model returned and the log-likelihood it built up.
runParticle :: (StatefulGen g m) => Model a -> g -> m (a, Double)
runParticle model gen = go 0 model
  where
    go !w (Pure x) = pure (x, w)
    go !w (Sample d k) = do
        x <- sampleDist d gen
        go w (k x)
    go !w (Observe dw m) = go (w + dw) m

-- | @n@ forward runs, each with its log-weight.
importanceSamples :: (StatefulGen g m) => Int -> Model a -> g -> m (V.Vector (a, Double))
importanceSamples n model gen = V.replicateM n (runParticle model gen)

{- | Turn log-weights into weights that add up to 1. The largest is subtracted first, since
a likelihood over a lot of data is far too small to exponentiate on its own.
-}
normalizedLogWeights :: VU.Vector Double -> VU.Vector Double
normalizedLogWeights ws = VU.map (\w -> exp (w - logZ)) ws
  where
    logZ = logSumExp ws

-- | The weighted average of @f@ over the samples.
posteriorMean :: V.Vector (a, Double) -> (a -> Double) -> Double
posteriorMean samples f = VU.sum (VU.zipWith (*) weights values)
  where
    weights = normalizedLogWeights (VU.convert (V.map snd samples))
    values = VU.convert (V.map (f . fst) samples)

-- | The weighted average of @f@ and its variance, normalizing the weights only once.
posteriorMeanVariance :: V.Vector (a, Double) -> (a -> Double) -> (Double, Double)
posteriorMeanVariance samples f = (mean, variance)
  where
    weights = normalizedLogWeights (VU.convert (V.map snd samples))
    values = VU.convert (V.map (f . fst) samples)
    mean = VU.sum (VU.zipWith (*) weights values)
    second = VU.sum (VU.zipWith (\w x -> w * x * x) weights values)
    -- Rounding can take a tiny variance below zero.
    variance = max 0 (second - mean * mean)
