{-# LANGUAGE OverloadedStrings #-}

-- | The engine as a web application. It's apart from the port so the tests can run it too.
module Engine (engine) where

import Control.Concurrent.QSem (QSem, newQSem, signalQSem, waitQSem)
import Control.Exception (bracket_)
import Control.Monad.IO.Class (liftIO)
import Credence.Demo (runDemo)
import Credence.Wire (requestErrorMessage, validateRunRequest)
import Data.Aeson (eitherDecode, encode)
import Data.Bifunctor (first)
import Data.ByteString.Builder (lazyByteString)
import Data.Text.Lazy qualified as TL
import Network.HTTP.Types.Status (status400)
import Network.Wai (Application)
import System.Random.MWC (createSystemRandom)
import Web.Scotty (
    ActionM,
    body,
    post,
    scottyApp,
    setHeader,
    setMaxRequestBodySize,
    status,
    stream,
    text,
 )

engine :: IO Application
engine = do
    -- Only this many runs work at once. The rest wait for one of them to finish.
    slots <- newQSem 8
    scottyApp $ do
        -- In kilobytes. The longest list a run can bring takes up about 200.
        setMaxRequestBodySize 512
        post "/run" (answer slots)

{- | Run a request on its own connection. If the reader leaves, the next line fails to send
and the run stops there.
-}
answer :: QSem -> ActionM ()
answer slots = do
    -- The page comes from another port, so the browser needs to be told it may read this.
    setHeader "Access-Control-Allow-Origin" "*"
    request <- body
    case eitherDecode request >>= first requestErrorMessage . validateRunRequest of
        Left problem -> do
            status status400
            text (TL.pack problem)
        Right run -> do
            setHeader "Content-Type" "application/x-ndjson"
            gen <- liftIO createSystemRandom
            stream $ \send flush ->
                bracket_ (waitQSem slots) (signalQSem slots) $
                    runDemo run gen $ \frame -> do
                        send (lazyByteString (encode frame <> "\n"))
                        flush
