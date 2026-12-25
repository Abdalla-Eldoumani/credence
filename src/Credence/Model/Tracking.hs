{- | Something is moving, and every reading of where it is comes out a bit wrong.

It wanders by a random amount at each step and is read once per step. Everything is Normal,
so a Kalman filter gives the exact answer and the tests compare against one.
-}
module Credence.Model.Tracking (
    trackingModel,
    trueTrajectory,
    trajectoryObservations,
    trackQ,
    trackR,
    trackX0,
) where

import Control.Monad.ST (runST)
import Credence.Distribution (logDensityDist, normalDist, sampleDist)
import Credence.Inference.SMC (StateSpace (..))
import Data.Vector.Unboxed qualified as VU
import Data.Word (Word32)
import System.Random.MWC (initialize)

-- | How far it moves in a step, as a standard deviation.
trackQ :: Double
trackQ = 0.6

-- | How far off a reading is, as a standard deviation.
trackR :: Double
trackR = 1.0

-- | Where it probably starts.
trackX0 :: Double
trackX0 = 0.0

-- | How unsure the start is, as a standard deviation.
trackInitSigma :: Double
trackInitSigma = 1.0

trackingModel :: StateSpace Double
trackingModel =
    StateSpace
        { ssInit = normalDist trackX0 trackInitSigma
        , ssTransition = (`normalDist` trackQ)
        , ssLogLik = \x y -> logDensityDist (normalDist x trackR) y
        }

-- | A path of @n@ steps made by the model's own rules, the same one for the same seed.
trueTrajectory :: VU.Vector Word32 -> Int -> [Double]
trueTrajectory seed n = runST $ do
    g <- initialize seed
    let walk 0 _ = pure []
        walk k prev = do
            next <- sampleDist (normalDist prev trackQ) g
            rest <- walk (k - 1) next
            pure (next : rest)
    walk n trackX0

-- | One noisy reading of each point on a path. Give it a different seed from the path's.
trajectoryObservations :: VU.Vector Word32 -> [Double] -> [Double]
trajectoryObservations seed states = runST $ do
    g <- initialize seed
    mapM (\x -> sampleDist (normalDist x trackR) g) states
