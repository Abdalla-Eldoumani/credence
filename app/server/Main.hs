{-# LANGUAGE OverloadedStrings #-}

{- | The engine behind the web page. Post a run to @\/run@ and it answers with one line of
JSON at a time while it works, for example

    curl -d '{"method":"MH","dataset":{"tag":"Coin","flips":[true,true,false]},"samples":20000}' localhost:3001/run

It only listens on this machine.
-}
module Main (main) where

import Engine (engine)
import Network.Wai.Handler.Warp (defaultSettings, runSettings, setHost, setPort)

main :: IO ()
main = do
    app <- engine
    putStrLn "The engine is at http://127.0.0.1:3001. Ctrl-C stops it."
    runSettings (setHost "127.0.0.1" (setPort 3001 defaultSettings)) app
