# Each line is one mistake in an effect. Does it get past the compiler?
cd "$(dirname "$0")"
try() { printf 'module Mistake where\nimport Pattern\nimport Signal\nimport Light\nimport Effects\nmine :: Layer\nmine = %s\n' "$2" > /tmp/m/Mistake.hs
  if ghc -v0 -fno-code -i../lights /tmp/m/Mistake.hs > /tmp/m/log 2>&1; then echo "MISSED  $1"; else echo "caught  $1: $(grep -m1 -A1 '•' /tmp/m/log | tr -s ' \n' ' ')"; fi; }
mkdir -p /tmp/m
try "none, this one is right"        'fromAbove $ trail 0.9 $ dot . spin time'
try "a picture never mapped to lights" 'trail 0.9 $ dot . spin time'
try "mapped twice"                    'fromAbove $ fromSide fire'
try "colour where a number goes"      'fromAbove $ trail (rgb 1 0 0) dot'
try "forgot an argument"              'fromAbove $ trail dot'
try "wrong order of arguments"        'fromAbove $ trail dot 0.9'
try "compare on a value only the board knows" 'fromAbove $ \(Point u _) -> if u > 0 then rgb 1 0 0 else rgb 0 0 1'
try "a rhythm used as a number"       'fromAbove $ \_ -> grey (euclid 3 8)'
try "misspelt knob"                   'hook sped (const 1) (fromAbove ripples)'
try "misspelt name in a string"       'hookNamed "sped" (const 1) (fromAbove ripples)'
try "trail of 9 instead of 0.9"       'fromAbove $ trail 9 dot'
try "red and blue swapped"            'fromAbove $ \(Point u v) -> rgb v 0 u'
try "delays a trail, which can't rewind" 'delay time (fromAbove comets)'
