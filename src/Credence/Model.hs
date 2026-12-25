{-# LANGUAGE GADTs #-}

{- | The language itself. A model is a program that draws random values and scores the data
against them.

A 'Model' is a plain data structure, and building one runs nothing. Each inference method
walks the same structure and decides for itself what a draw and a score mean, which is how
one model runs under several methods. The design follows Scibior, Ghahramani and Gordon,
"Practical Probabilistic Programming with Monads" (Haskell Symposium 2015).
-}
module Credence.Model (
    Model (..),
    sample,
    observe,
    coinModel,
) where

import Credence.Distribution (Dist, bernoulliDist, betaDist, logDensityDist)

-- The bind below is the usual one for a free monad. '>=>' is defined through '>>=', so
-- using it here would go in a circle.
{-# ANN module ("HLint: ignore Use >=>" :: String) #-}

data Model a where
    Pure :: a -> Model a
    -- | Draw a value and carry on with it.
    Sample :: Dist a -> (a -> Model b) -> Model b
    -- | Multiply this run's likelihood by a factor, given as its logarithm.
    Observe :: Double -> Model b -> Model b

instance Functor Model where
    fmap f m = m >>= (Pure . f)

instance Applicative Model where
    pure = Pure
    mf <*> mx = mf >>= \f -> fmap f mx

instance Monad Model where
    Pure x >>= f = f x
    Sample d k >>= f = Sample d (\x -> k x >>= f)
    Observe w m >>= f = Observe w (m >>= f)

-- | Draw one value.
sample :: Dist a -> Model a
sample d = Sample d Pure

{- | Score the data: @observe w@ adds @w@ to the run's log-likelihood. It's usually
'logDensityDist' of some distribution at a value that was measured.
-}
observe :: Double -> Model ()
observe w = Observe w (Pure ())

{- | How often does this coin land heads? The prior is Beta(@a@, @b@), so after @h@ heads
and @t@ tails the exact answer is Beta(@a + h@, @b + t@).
-}
coinModel :: Double -> Double -> [Bool] -> Model Double
coinModel a b flips = do
    theta <- sample (betaDist a b)
    mapM_ (observe . logDensityDist (bernoulliDist theta)) flips
    pure theta
