-- | What the page runs after compiling a patch: it leaves the bytes in a file.
module Main (main) where

import qualified Data.ByteString as Bytes

import Format (save)
import Mine (patchToSend)
import Patch (build)

main :: IO ()
main = case save 25 (build patchToSend) of
  Left why -> errorWithoutStackTrace why
  Right bytes -> Bytes.writeFile "out.patch" bytes >> putStrLn "made out.patch"
