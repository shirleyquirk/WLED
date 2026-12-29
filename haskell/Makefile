# Needs ghc, gcc, hlint, ormolu and QuickCheck, all from Ubuntu 24.04:
#   apt install ghc gcc hlint ormolu libghc-quickcheck2-dev
# MicroHs is optional: make mhs MHSDIR=<its source, built>
# So is Copilot: make copilot, with libghc-copilot-dev and libghc-copilot-c99-dev
WARN = -Wall -Wincomplete-record-updates -Wincomplete-uni-patterns -Wmissing-export-lists -Werror
# Which compiler. QuickCheck from Ubuntu needs Ubuntu's own: make check HC=/usr/bin/ghc
HC = ghc
# Plain Haskell and one small extra. GHC turns on many more unless told not to.
LANGUAGE = -XHaskell2010 -XDeriveTraversable
GHC = $(HC) -O $(WARN) $(LANGUAGE)
SOURCES = $(wildcard lights/*.hs test/*.hs copilot/*.hs microhs/*.hs) Sketch.hs

check: build/programs.h laws sketch
	$(CC) -O1 -g -fsanitize=address,undefined -fno-sanitize-recover -Wall -Wno-unused-variable -Ibuild -Iboard/main -o build/check board/check.c board/main/player.c -lm
	cd build && ./check

build/programs.h: $(wildcard lights/*.hs)
	mkdir -p build
	$(GHC) -ilights -outputdir build/o -o build/lights lights/Main.hs
	cd build && ./lights

laws:
	mkdir -p build
	$(GHC) -ilights -outputdir build/o-laws -o build/laws test/Properties.hs
	build/laws

sketch:
	mkdir -p build
	$(GHC) -outputdir build/o-sketch -o build/sketch Sketch.hs
	cd build && ./sketch

copilot:
	mkdir -p build
	$(GHC) -ilights -outputdir build/o-copilot -o build/copilot copilot/Main.hs

# The rules in STYLE.md that a computer can check.
style:
	ormolu --mode check $(SOURCES)
	hlint $(SOURCES)

format:
	ormolu --mode inplace $(SOURCES)

# The same source through the small compiler: its output must be byte for byte the same.
mhs: build/programs.h
	mkdir -p build/mhs
	cd build/mhs && MHSDIR=$(MHSDIR) $(MHSDIR)/bin/mhs -i../../lights Main -olights && ./lights
	cmp build/programs.h build/mhs/programs.h
	cmp build/expected.txt build/mhs/expected.txt

clean:
	rm -rf build

.PHONY: check laws sketch copilot style format mhs clean
