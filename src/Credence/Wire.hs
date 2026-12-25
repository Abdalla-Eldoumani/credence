{- | What the page and the engine say to each other, as JSON.

The page posts a 'RunRequest'. The engine answers with one 'Frame' per line, each a better
answer than the one before.
-}
module Credence.Wire (
    Method (..),
    Dataset (..),
    RunRequest (..),
    Frame (..),
    maxSamples,
    maxDatasetLength,
    RequestError (..),
    requestErrorMessage,
    validateRunRequest,
) where

import Data.Aeson (
    FromJSON (..),
    Options (..),
    SumEncoding (..),
    ToJSON (..),
    defaultOptions,
    genericParseJSON,
    genericToJSON,
 )
import Data.Char (toLower)
import Data.List (stripPrefix)
import GHC.Generics (Generic)

data Method = Importance | MH
    deriving (Eq, Show, Generic)

instance FromJSON Method

-- | The data for a run. Which kind it is decides which model runs.
data Dataset
    = Coin {datasetFlips :: [Bool]}
    | Regression {datasetPoints :: [(Double, Double)]}
    | Localization {datasetReadings :: [Double]}
    | Tracking {datasetObservations :: [Double]}
    | Mixture {datasetMixturePoints :: [Double]}
    deriving (Eq, Show, Generic)

-- | For example @{"tag": "Coin", "flips": [true, false]}@.
instance FromJSON Dataset where
    parseJSON =
        genericParseJSON
            (without "dataset"){sumEncoding = TaggedObject{tagFieldName = "tag", contentsFieldName = "contents"}}

data RunRequest = RunRequest
    { runMethod :: Method
    , runDataset :: Dataset
    , runSamples :: Int
    }
    deriving (Eq, Show, Generic)

instance FromJSON RunRequest where
    parseJSON = genericParseJSON (without "run")

-- | The answer so far, part of the way through a run.
data Frame = Frame
    { frameSamples :: Int
    -- ^ How many samples the run has drawn.
    , frameMeans :: [Double]
    -- ^ The estimate of each unknown. The mixture has three, every other model has one.
    , frameSds :: [Double]
    -- ^ How sure it is of each, as a standard deviation.
    , frameEffectiveSampleSize :: Maybe Double
    -- ^ How many samples still count once they're weighted. Metropolis doesn't weight them.
    , frameAcceptanceRate :: Maybe Double
    -- ^ How often a Metropolis chain moved.
    , frameDraws :: [Double]
    -- ^ A few values to draw, spread the way the answer is.
    }
    deriving (Eq, Show, Generic)

instance ToJSON Frame where
    toJSON = genericToJSON (without "frame")

-- | Field names in JSON are the ones here without the prefix.
without :: String -> Options
without prefix = defaultOptions{fieldLabelModifier = \name -> maybe name lowerFirst (stripPrefix prefix name)}
  where
    lowerFirst name = map toLower (take 1 name) <> drop 1 name

-- | The most samples one run can ask for.
maxSamples :: Int
maxSamples = 200000

-- | The most data one run can bring. Every sample reads all of it.
maxDatasetLength :: Int
maxDatasetLength = 4096

data RequestError
    = NonPositiveSamples Int
    | SamplesTooLarge Int
    | DatasetTooLong Int
    | EmptyTrackingObservations
    deriving (Eq, Show)

requestErrorMessage :: RequestError -> String
requestErrorMessage (NonPositiveSamples n) =
    "samples must be at least 1, got " <> show n
requestErrorMessage (SamplesTooLarge n) =
    "samples can be at most " <> show maxSamples <> ", got " <> show n
requestErrorMessage (DatasetTooLong n) =
    "the data can have at most " <> show maxDatasetLength <> " entries, got " <> show n
requestErrorMessage EmptyTrackingObservations =
    "tracking needs at least one observation"

-- | Turn a request down before any work starts on it, or hand it back unchanged.
validateRunRequest :: RunRequest -> Either RequestError RunRequest
validateRunRequest request
    | n <= 0 = Left (NonPositiveSamples n)
    | n > maxSamples = Left (SamplesTooLarge n)
    | len > maxDatasetLength = Left (DatasetTooLong len)
    | Tracking [] <- runDataset request = Left EmptyTrackingObservations
    | otherwise = Right request
  where
    n = runSamples request
    len = case runDataset request of
        Coin flips -> length flips
        Regression points -> length points
        Localization readings -> length readings
        Tracking observations -> length observations
        Mixture points -> length points
