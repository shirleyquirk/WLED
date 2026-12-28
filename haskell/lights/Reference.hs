-- The plain meaning of a light, worked out the slow way, to check the board against.
module Reference (frames) where

import Pattern
import Signal
import Light
import Table

-- The colours of each light, frame by frame.
frames :: Light -> Double -> [Double] -> [(Double, Double, Double)] -> [[Double]]
frames (Light r g b c) dt times places = go empty times
  where
    outs = [ clamp 0 1 (v * c) | v <- [r, g, b] ]
    nodes = reach outs
    go _ [] = []
    go old (t : ts) = concat [ map (get (values phases t p)) outs | p <- places ] : go phases ts
      where phases = foldl (\tab s -> case op s of
              Phase -> put (ident s) (maybe 0 id (find (ident s) old) + dt * get (values tab t (0, 0, 0)) (head (args s))) tab
              _     -> tab) empty nodes
    get t s = maybe (error "lost a signal") id (find (ident s) t)
    values phases t (px, py, ph) = foldl (\tab s -> put (ident s) (value phases t (px, py, ph) (map (get tab) (args s)) s) tab) empty nodes
    value phases t (px, py, ph) as s = case op s of
      Const v -> v; Now -> t; Place i -> [px, py, ph] !! i; Knob _ v _ _ -> v
      Phase -> maybe 0 id (find (ident s) phases); Named _ -> head as
      Play _ p -> played p as
      o -> maybe (error "not a sum") id (arith o as)

played :: Pattern Double -> [Double] -> Double
played p [t, a, d, s, r] = maximum (0 : [ v * level (num (e - b)) (t - num b) | Event b e v <- query p recent ])
  where
    recent = Span (toRational (t - r)) (toRational t)
    num = fromRational
    level held x | x < 0 = 0
                 | x < held = on x
                 | otherwise = on held * max 0 (1 - (x - held) / r)
    on x | x < a = x / a
         | otherwise = max s (1 - (1 - s) * (x - a) / d)
played _ _ = error "an envelope has four parts"
