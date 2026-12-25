{- | These numbers came from a few groups. Where is the middle of each group?

The same model is written two ways. 'gaussianMixture' also guesses which group every point
came from. 'gaussianMixtureCollapsed' adds that guess up over all the groups instead, which
gives the same answer and far fewer things to get right at once.

Nothing in the model says which group is first, so the middles come out in any order. Sort
them before you average, or every one of them averages out to the same number.
-}
module Credence.Model.Mixture (
    gaussianMixture,
    gaussianMixtureCollapsed,
) where

import Credence (logSumExp)
import Credence.Distribution (categoricalDist, logDensityDist, normalDist)
import Credence.Model (Model, observe, sample)
import Data.Vector.Unboxed qualified as VU

-- | The middle of each group, guessing a group for every point along the way.
gaussianMixture ::
    -- | prior mean of every middle
    Double ->
    -- | prior standard deviation of every middle
    Double ->
    -- | how big each group is, relative to the others; one number per group
    [Double] ->
    -- | how far a point usually sits from its middle, as a standard deviation
    Double ->
    -- | the points
    [Double] ->
    Model [Double]
gaussianMixture mu0 sigma0 weights sigma points = do
    means <- mapM (const (sample (normalDist mu0 sigma0))) weights
    let meanVec = VU.fromList means
        catWeights = VU.fromList weights
    mapM_
        ( \point -> do
            z <- sample (categoricalDist catWeights)
            observe (logDensityDist (normalDist (meanVec VU.! z) sigma) point)
        )
        points
    pure means

-- | The same, with the group of each point summed out. Takes the same arguments.
gaussianMixtureCollapsed :: Double -> Double -> [Double] -> Double -> [Double] -> Model [Double]
gaussianMixtureCollapsed mu0 sigma0 weights sigma points = do
    means <- mapM (const (sample (normalDist mu0 sigma0))) weights
    let logWeights = map log weights
        logTotal = log (sum weights)
        logLikelihood point =
            logSumExp
                ( VU.fromList
                    [ logW + logDensityDist (normalDist m sigma) point
                    | (logW, m) <- zip logWeights means
                    ]
                )
                - logTotal
    mapM_ (observe . logLikelihood) points
    pure means
