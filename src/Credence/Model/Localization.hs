-- | Where is it? One hidden position, read several times by sensors that are a bit off.
module Credence.Model.Localization (
    localize,
) where

import Credence.Distribution (logDensityDist, normalDist)
import Credence.Model (Model, observe, sample)

{- | The hidden position, given a Normal prior and Normal noise of a known size. The exact
answer is Normal too.
-}
localize ::
    -- | prior mean
    Double ->
    -- | prior standard deviation
    Double ->
    -- | how far off a sensor usually is, as a standard deviation
    Double ->
    -- | the readings
    [Double] ->
    Model Double
localize mu0 sigma0 sigma readings = do
    theta <- sample (normalDist mu0 sigma0)
    mapM_ (observe . logDensityDist (normalDist theta sigma)) readings
    pure theta
