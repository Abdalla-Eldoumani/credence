{-# LANGUAGE BangPatterns #-}
{-# LANGUAGE ExistentialQuantification #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE RankNTypes #-}

{- | A record of one run of a model. It holds every random choice the run made, in order,
and how well the run explained the data.

Metropolis-Hastings changes one choice in the record and replays the model around it. A
choice is named by its position in the run, first is 0, so replay only makes sense for
models that make the same choices in the same order every time.
-}
module Credence.Trace (
    Address,
    Entry (..),
    Trace (..),
    emptyTrace,
    traceAddresses,
    traceLogWeight,
    traceTotalLogPrior,
    traceSize,
    traceModel,
    replayModel,
) where

import Credence.Distribution (Dist, logDensityDist, sampleDist)
import Credence.Model (Model (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import System.Random.Stateful (StatefulGen)
import Unsafe.Coerce (unsafeCoerce)

-- | Which random choice this is, counting from 0.
type Address = Int

-- | One random choice. 'Sample' hides the type of its value, so this has to as well.
data Entry = forall a. Entry
    { entryValue :: a
    , entryLogPrior :: Double
    -- ^ Log-density of the value under the distribution it was drawn from.
    , entryResample :: forall g m. (StatefulGen g m) => g -> m (a, Double)
    -- ^ Another draw from the same distribution, with its log-density.
    }

data Trace = Trace
    { traceChoices :: Map Address Entry
    , traceObserveWeight :: Double
    -- ^ Sum of the run's 'Observe' increments.
    }

emptyTrace :: Trace
emptyTrace = Trace Map.empty 0

traceAddresses :: Trace -> [Address]
traceAddresses = Map.keys . traceChoices

-- | The log-likelihood of the data in this run, the same number importance sampling uses.
traceLogWeight :: Trace -> Double
traceLogWeight = traceObserveWeight

-- | The log-density of all the run's choices together.
traceTotalLogPrior :: Trace -> Double
traceTotalLogPrior = Map.foldl' (\ !acc e -> acc + entryLogPrior e) 0 . traceChoices

traceSize :: Trace -> Int
traceSize = Map.size . traceChoices

-- | Run a model forward and record it.
traceModel :: (StatefulGen g m) => Model a -> g -> m (a, Trace)
traceModel model = replayModel model emptyTrace

{- | Run a model again, reusing the recorded choices and drawing only the missing ones.
Everything is rescored on the way, so the new record stands on its own.
-}
replayModel :: (StatefulGen g m) => Model a -> Trace -> g -> m (a, Trace)
replayModel model (Trace stored _) gen = go 0 Map.empty 0 model
  where
    go !_ !choices !w (Pure x) = pure (x, Trace choices w)
    go !addr !choices !w (Sample d k) = do
        x <- maybe (sampleDist d gen) (pure . storedValue) (Map.lookup addr stored)
        go (addr + 1) (Map.insert addr (entryFor d x) choices) w (k x)
    go !addr !choices !w (Observe dw m) = go addr choices (w + dw) m

entryFor :: Dist a -> a -> Entry
entryFor d x =
    Entry
        { entryValue = x
        , entryLogPrior = logDensityDist d x
        , entryResample = \g -> do y <- sampleDist d g; pure (y, logDensityDist d y)
        }

{- | A recorded value at the type its 'Sample' wants. The types agree because the same
position in the same model is the same 'Sample' every run, which GHC can't see.
-}
storedValue :: Entry -> a
storedValue (Entry v _ _) = unsafeCoerce v
