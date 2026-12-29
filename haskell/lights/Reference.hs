-- The plain meaning of a light, worked out the slow way, to check the board against.
module Reference (frames) where

import Data.Bits (xor)
import Pattern
import Signal
import Light
import Program
import Table

type Canvas = Table (Table [Double])            -- by row, then column

-- The colours of each light, tick by tick.
frames :: Layer -> Double -> [Double] -> [(Double, Double, Double)] -> [[Double]]
frames layer dt times places = go [ (called p, empty) | p <- ps ] (map (const empty) ps) times
  where
    ps = passes layer
    go _ _ [] = []
    go canvases phases (t : ts) = concat [ map (get tab) (outputs final) | (nth, p) <- zip [0 ..] places
                                       , let tab = values final (last phases') canvases' t nth p ] : go canvases' phases' ts
      where
        final = last ps
        phases' = [ foldl (step' p t) empty' (reach (outputs p)) | (p, old) <- zip ps phases, let empty' = old ]
        step' _ t' tab s = case op s of
          Phase -> put (ident s) (maybe 0 id (find (ident s) tab) + dt * still t' (head (args s))) tab
          _     -> tab
        canvases' = foldl fill canvases (zip (init ps) phases')
        fill cs (p, ph) = [ if n == called p then (n, new) else (n, c) | (n, c) <- cs ]
          where new = case size p of
                  Just (Cells n) -> rowsOf n n (\i j -> cellAt (-1) (centre n i, centre n j, 0))
                  _              -> rowsOf (length places) 1 (\i _ -> cellAt i (places !! i))
                rowsOf w h f = foldl (\rows j -> put j (foldl (\row i -> put i (f i j) row) empty [0 .. w - 1]) rows) empty [0 .. h - 1 :: Int]
                cellAt nth at = let tab = values p ph cs t nth at in map (get tab) (outputs p)
                centre n i = (2 * fromIntegral i + 1) / fromIntegral n - 1
    still t s = get (foldl (\tab n -> put (ident n) (value empty [] t 0 (0, 0, 0) (map (get tab) (args n)) n) tab) empty (reach [s])) s
    get t s = maybe (error "lost a signal") id (find (ident s) t)
    values p ph cs t nth place = foldl (\tab s -> put (ident s) (value ph cs t nth place (map (get tab) (args s)) s) tab) empty (reach (outputs p))
    value ph cs t nth (px, py, pz) as s = case op s of
      Const v -> v; Now -> t; Here i -> [px, py, pz] !! i; Knob _ v _ _ -> v
      Phase -> maybe 0 id (find (ident s) ph); Named _ -> head as
      Play _ p -> played p as
      Noise -> noisy (head as) (last as)
      Look i m -> let kept = maybe empty id (lookup (name m) cs) in case grid m of
        Cells n -> blend i n kept as
        Lights  -> maybe 0 (!! i) (find 0 kept >>= find nth)
      o -> maybe (error "not a sum") id (arith o as)

-- Between four cells, a mix of them. Off the edge, nothing.
blend :: Int -> Int -> Canvas -> [Double] -> Double
blend i n canvas uv = sum [ wu * wv * at (cu + du) (cv + dv) | (du, wu) <- [(0, 1 - fu), (1, fu)], (dv, wv) <- [(0, 1 - fv), (1, fv)] ]
  where
    [(cu, fu), (cv, fv)] = [ (floor a, a - fromIntegral (floor a :: Int)) | p <- uv, let a = (p + 1) / 2 * fromIntegral n - 0.5 ]
    at a b | a < 0 || b < 0 || a >= n || b >= n = 0
           | otherwise = maybe 0 (!! i) (find b canvas >>= find a)

-- Random at whole numbers, smooth between them.
noisy :: Double -> Double -> Double
noisy u v = mix (ease fv) (mix (ease fu) (at 0 0) (at 1 0)) (mix (ease fu) (at 0 1) (at 1 1))
  where
    iu = floor u :: Integer; iv = floor v :: Integer
    fu = u - fromInteger iu; fv = v - fromInteger iv
    ease a = a * a * (3 - 2 * a)
    mix k a b = a + (b - a) * k
    at du dv = fromInteger (scramble ((iu + du) * 374761393 + (iv + dv) * 668265263) `div` 65536) / 65535
    scramble h0 = let h1 = h0 `mod` w; h2 = (h1 `xor'` (h1 `div` 8192)) * 1274126177 `mod` w in h2 `xor'` (h2 `div` 65536)
    w = 4294967296 :: Integer
    xor' a b = toInteger ((fromInteger a :: Word) `xor` fromInteger b)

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
