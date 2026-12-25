-- | What line are these points scattered around? One slope, through the origin.
module Credence.Model.Regression (
    linearRegression,
) where

import Credence.Distribution (logDensityDist, normalDist)
import Credence.Model (Model, observe, sample)

{- | The slope @w@ of @y = w * x@, given a Normal prior on it and Normal noise of a known
size on every @y@. The exact answer is Normal too.
-}
linearRegression ::
    -- | prior mean of the slope
    Double ->
    -- | prior standard deviation of the slope
    Double ->
    -- | how far a point usually sits from the line, as a standard deviation
    Double ->
    -- | the points
    [(Double, Double)] ->
    Model Double
linearRegression mu0 sigma0 sigmaL pts = do
    w <- sample (normalDist mu0 sigma0)
    mapM_ (\(x, y) -> observe (logDensityDist (normalDist (w * x) sigmaL) y)) pts
    pure w
