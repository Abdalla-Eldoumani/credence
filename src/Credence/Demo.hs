{- | Runs the models on the web page, a few samples at a time, and hands over the answer so
far after each few.
-}
module Credence.Demo (
    runDemo,
) where

import Control.Monad (foldM_)
import Credence.Inference.Importance (importanceSamples, posteriorMeanVariance)
import Credence.Inference.MH (mhStart, mhSteps)
import Credence.Inference.SMC (
    CloudStep (..),
    FilterStep (..),
    effectiveSampleSize,
    filterStep,
    startPopulation,
    systematicResample,
 )
import Credence.Model (Model, coinModel)
import Credence.Model.Localization (localize)
import Credence.Model.Mixture (gaussianMixtureCollapsed)
import Credence.Model.Regression (linearRegression)
import Credence.Model.Tracking (trackingModel)
import Credence.Wire (Dataset (..), Frame (..), Method (..), RunRequest (..))
import Data.List (sort)
import Data.Vector qualified as V
import Data.Vector.Unboxed qualified as VU
import System.Random.Stateful (StatefulGen)

-- | How many frames a run is cut into.
frameCount :: Int
frameCount = 40

-- | How many values each frame brings to be drawn.
drawCount :: Int
drawCount = 60

{- | Work through a request, calling @emit@ with each frame as soon as it's ready.

Every frame builds on the last one. Importance sampling keeps all its samples and adds more,
and a Metropolis chain carries on from where it stopped. The particle filter takes the whole
crowd along and has one frame for each reading.
-}
runDemo :: forall g m. (StatefulGen g m) => RunRequest -> g -> (Frame -> m ()) -> m ()
runDemo request gen emit = case runDataset request of
    Coin flips -> infer (pure <$> coinModel 2 2 flips)
    Regression points -> infer (pure <$> linearRegression 0 3 1 points)
    Localization readings -> infer (pure <$> localize 0 5 1 readings)
    Mixture points -> infer (sort <$> gaussianMixtureCollapsed 0 10 [1, 1, 1] 0.7 points)
    Tracking observations -> track observations
  where
    infer :: Model [Double] -> m ()
    infer model = case runMethod request of
        Importance -> importance model
        MH -> metropolis model

    importance model = foldM_ next V.empty batches
      where
        next before n = do
            samples <- (before <>) <$> importanceSamples n model gen
            let logWeights = VU.convert (V.map snd samples)
            -- The samples come from the prior, so what's drawn has to be picked by weight.
            picked <- systematicResample drawCount logWeights gen
            emit
                (summarize samples)
                    { frameEffectiveSampleSize = Just (effectiveSampleSize logWeights)
                    , frameDraws = concatMap (fst . (samples V.!)) (VU.toList picked)
                    }
            pure samples

    metropolis model = do
        start <- mhStart model gen
        foldM_ next (V.empty, 0, 0, start) batches
      where
        next (before, stepsBefore, movedBefore, here) n = do
            (visited, accepted, there) <- mhSteps n model here gen
            let samples = before <> V.map (,0) visited
                steps = stepsBefore + n
                moved = movedBefore + accepted
            emit
                (summarize samples)
                    { frameSamples = steps
                    , frameAcceptanceRate = Just (fromIntegral moved / fromIntegral steps)
                    , frameDraws = concat (thin drawCount visited)
                    }
            -- A chain starts wherever the prior puts it. Once there's a second frame, the
            -- first one is left out of the answer.
            pure (if stepsBefore == 0 then V.empty else samples, steps, moved, there)

    track observations = do
        start <- startPopulation (runSamples request) trackingModel gen
        foldM_ next start observations
      where
        next crowd observation = do
            (crowd', step) <- filterStep 0.5 trackingModel crowd observation gen
            picked <- systematicResample drawCount (VU.map log (csWeights step)) gen
            emit
                Frame
                    { frameSamples = runSamples request
                    , frameMeans = [fsMean (csStep step)]
                    , frameSds = [sqrt (fsVariance (csStep step))]
                    , frameEffectiveSampleSize = Just (fsEss (csStep step))
                    , frameAcceptanceRate = Nothing
                    , frameDraws = VU.toList (VU.backpermute (csStates step) picked)
                    }
            pure crowd'

    batches = replicate whole size <> [rest | rest > 0]
      where
        size = max 1 (runSamples request `div` frameCount)
        (whole, rest) = runSamples request `divMod` size

-- | The estimate and its spread for every unknown, with nothing to draw yet.
summarize :: V.Vector ([Double], Double) -> Frame
summarize samples =
    Frame
        { frameSamples = V.length samples
        , frameMeans = map fst estimates
        , frameSds = map (sqrt . snd) estimates
        , frameEffectiveSampleSize = Nothing
        , frameAcceptanceRate = Nothing
        , frameDraws = []
        }
  where
    unknowns = length (fst (V.head samples))
    estimates = [posteriorMeanVariance samples (!! i) | i <- [0 .. unknowns - 1]]

-- | At most @k@ of the values, evenly spaced.
thin :: Int -> V.Vector a -> [a]
thin k xs
    | V.length xs <= k = V.toList xs
    | otherwise = [xs V.! (i * V.length xs `div` k) | i <- [0 .. k - 1]]
