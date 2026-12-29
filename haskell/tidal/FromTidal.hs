{-# LANGUAGE OverloadedStrings #-}
-- Rhythms from Tidal's own library (GPL-3.0). Tidal doesn't say when a pattern comes round again,
-- so the number of cycles has to be given.
module FromTidal where

import qualified Sound.Tidal.Core as T
import qualified Sound.Tidal.ParseBP as T ()
import qualified Sound.Tidal.Pattern as T
import qualified Sound.Tidal.UI as T
import Pattern
import Signal
import Light
import Effects

tidal :: Integer -> T.Pattern Double -> Pattern Double
tidal n p = Pattern n $ \(Span a b) ->
  [ Event s e (T.value ev) | ev <- T.queryArc p (T.Arc a b), Just (T.Arc s e) <- [T.whole ev], T.eventHasOnset ev ]

climbing :: Layer
climbing at = palette ember . delay (height at) . play ring . tidal 4 $
  T.every 4 T.rev $ T.off 0.125 (T.|* 0.5) "1(3,8) <0.5 1>"
