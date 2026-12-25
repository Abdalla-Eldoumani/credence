{-# LANGUAGE RankNTypes #-}

{- | Six distributions, each one a way to draw a value paired with a way to score it.

The pair has to agree on what its parameters mean. A Gamma sampler that reads its second
argument as a rate and a density that reads it as a scale are both fine alone and wrong
together, so the tests check every sampler against the moments its density implies.
-}
module Credence.Distribution (
    Dist (..),
    bernoulliDist,
    betaDist,
    normalDist,
    gammaDist,
    categoricalDist,
    uniformDist,
) where

import Credence (logSumExp)
import Data.Vector.Unboxed qualified as VU
import Numeric.SpecFunctions (logBeta, logGamma)
import System.Random.MWC.Distributions qualified as MWC
import System.Random.Stateful (StatefulGen, uniformRM)

data Dist a = Dist
    { sampleDist :: forall g m. (StatefulGen g m) => g -> m a
    , logDensityDist :: a -> Double
    -- ^ Log-density, or log-probability for a discrete value.
    }

-- | 'True' with probability @p@.
bernoulliDist :: Double -> Dist Bool
bernoulliDist p =
    Dist
        { sampleDist = MWC.bernoulli p
        , logDensityDist = \b -> if b then log p else log (1 - p)
        }

{- | Beta(a, b) on the open interval (0, 1). The ends are ruled out by hand because
@0 * log 0@ is NaN, and Beta(1, 1) would run into it at both of them.
-}
betaDist :: Double -> Double -> Dist Double
betaDist a b =
    Dist
        { sampleDist = MWC.beta a b
        , logDensityDist = \x ->
            if x > 0 && x < 1
                then (a - 1) * log x + (b - 1) * log (1 - x) - logBeta a b
                else negate (1 / 0)
        }

-- | Normal with a mean and a standard deviation (not a variance).
normalDist :: Double -> Double -> Dist Double
normalDist mu sigma =
    Dist
        { sampleDist = MWC.normal mu sigma
        , logDensityDist = \x ->
            -(0.5 * log (2 * pi * sigma * sigma)) - (x - mu) * (x - mu) / (2 * sigma * sigma)
        }

-- | Gamma with a shape and a scale (not a rate), so the mean is @k * theta@.
gammaDist :: Double -> Double -> Dist Double
gammaDist k theta =
    Dist
        { sampleDist = MWC.gamma k theta
        , logDensityDist = \x ->
            if x > 0
                then (k - 1) * log x - x / theta - k * log theta - logGamma k
                else negate (1 / 0)
        }

{- | An index into a list of weights, which don't have to add up to 1. An index outside the
list scores as impossible, since a model can be handed data that has one.
-}
categoricalDist :: VU.Vector Double -> Dist Int
categoricalDist weights =
    Dist
        { sampleDist = MWC.categorical weights
        , logDensityDist = \i ->
            if i >= 0 && i < VU.length weights
                then log (weights VU.! i) - logZ
                else negate (1 / 0)
        }
  where
    logZ = logSumExp (VU.map log weights)

-- | Uniform between two ends, both included.
uniformDist :: Double -> Double -> Dist Double
uniformDist lo hi =
    Dist
        { sampleDist = uniformRM (lo, hi)
        , logDensityDist = \x ->
            if x >= lo && x <= hi then negate (log (hi - lo)) else negate (1 / 0)
        }
