-- The same comets written three ways. The third also puts fire over them and hooks a knob.
module Chained where

import Data.Function ((&))
import Pattern
import Signal
import Light
import Effects

-- Dots and one dollar: reads from the last step back to the first, as Tidal does.
one :: Layer
one = fromAbove . trail 0.9 . (. mirror) . (. spin (time / 2)) $ dot

-- Dots bend the space, dollars do things to the picture.
two :: Layer
two = fromAbove $ trail 0.9 $ dot . spin (time / 2) . mirror

-- Ampersands: reads from first to last.
three :: Layer
three = dot . spin (time / 2) . mirror & trail 0.9 & fromAbove

-- And with everything: layers, a mapping for each, and a rhythm hooked to a knob.
whole' :: Layer
whole' = ripples . spin (time / 20)
       & fromAbove
       & hook speed (const beat)
       & over three
       & over (fire & fromSide)
  where beat = range 0.2 1.5 . play ring . every 4 rev $ euclid 3 8
