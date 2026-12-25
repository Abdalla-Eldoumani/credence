{-# LANGUAGE BangPatterns #-}

{- | Metropolis-Hastings keeps one run of the model, changes one of its random choices,
reruns the rest around it, and decides whether to move there.

This is the single-site version in Wingate, Stuhlmuller and Goodman, "Lightweight
Implementations of Probabilistic Programming Languages Via Transformational Compilation"
(AISTATS 2011). A move from trace @x@ to trace @x'@ is accepted with probability

    min(1, [ p(x') / p(x) ] * [ q(x | x') / q(x' | x) ])

where @p@ is how likely a trace is, choices and data together, and @q@ is how likely the
proposal was to suggest that move.

It only works on models that make the same choices in the same order every time.
-}
module Credence.Inference.MH (
    Position,
    mhStart,
    mhSteps,
    mhChain,
) where

import Control.Monad (foldM)
import Credence.Model (Model)
import Credence.Trace (
    Entry (..),
    Trace (..),
    replayModel,
    traceAddresses,
    traceLogWeight,
    traceModel,
    traceSize,
    traceTotalLogPrior,
 )
import Data.Map.Strict qualified as Map
import Data.Tuple (swap)
import Data.Vector qualified as V
import System.Random.Stateful (StatefulGen, uniformRM)

-- | Where a chain is, as its trace and what the model returned there.
type Position a = (Trace, a)

-- | Take one step. Also says whether the proposal was accepted.
mhStep :: (StatefulGen g m) => Model a -> Position a -> g -> m (Position a, Bool)
mhStep model here@(current, _) gen =
    case traceAddresses current of
        [] -> pure (here, False)
        addrs -> do
            i <- uniformRM (0, length addrs - 1) gen
            let site = addrs !! i
                old = traceChoices current Map.! site
            new <- redraw old gen
            (value, proposed) <-
                replayModel model current{traceChoices = Map.insert site new (traceChoices current)} gen
            let logTarget =
                    (traceTotalLogPrior proposed - traceTotalLogPrior current)
                        + (traceLogWeight proposed - traceLogWeight current)
                -- Each direction picks the site at random, then draws its value from the prior.
                logProposal =
                    (entryLogPrior old - log (fromIntegral (traceSize proposed)))
                        - (entryLogPrior new - log (fromIntegral (traceSize current)))
            u <- uniformRM (0, 1) gen
            pure $
                if log u < logTarget + logProposal
                    then ((proposed, value), True)
                    else (here, False)

-- | A fresh value for one choice, from the distribution the old one came from.
redraw :: (StatefulGen g m) => Entry -> g -> m Entry
redraw (Entry _ _ resample) gen = do
    (value, logPrior) <- resample gen
    pure Entry{entryValue = value, entryLogPrior = logPrior, entryResample = resample}

-- | Start a chain from one ordinary run of the model.
mhStart :: (StatefulGen g m) => Model a -> g -> m (Position a)
mhStart model gen = swap <$> traceModel model gen

{- | Carry a chain on for @n@ steps. Gives back the value at every step, how many
proposals were accepted, and where the chain is now.
-}
mhSteps :: (StatefulGen g m) => Int -> Model a -> Position a -> g -> m (V.Vector a, Int, Position a)
mhSteps n model start gen = do
    (end, visited, accepted) <- foldM step (start, [], 0) [1 .. n]
    pure (V.fromList (reverse visited), accepted, end)
  where
    step (here, visited, !accepted) _ = do
        (next@(_, value), moved) <- mhStep model here gen
        pure (next, value : visited, if moved then accepted + 1 else accepted)

{- | Run a chain of @n@ steps from the start. Gives back the value at every step, repeats
included, and the fraction of proposals that were accepted.
-}
mhChain :: (StatefulGen g m) => Int -> Model a -> g -> m (V.Vector a, Double)
mhChain n model gen = do
    start <- mhStart model gen
    (visited, accepted, _) <- mhSteps n model start gen
    pure (visited, fromIntegral accepted / fromIntegral (max 1 n))
