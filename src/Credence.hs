-- | The one piece of arithmetic everything else leans on.
module Credence (
    logSumExp,
) where

import Data.Vector.Unboxed qualified as VU

{- | @log (sum (map exp xs))@ without leaving log-space. Taking the largest out first keeps
every 'exp' at 1 or below, where the plain version would overflow or round to 0. An empty
list has no probability in it, so its answer is minus infinity.
-}
logSumExp :: VU.Vector Double -> Double
logSumExp xs
    | VU.null xs = negate (1 / 0)
    | otherwise = m + log (VU.sum (VU.map (\x -> exp (x - m)) xs))
  where
    m = VU.maximum xs
