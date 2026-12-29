# Needs ghc and gcc. MicroHs is optional: make mhs MHSDIR=<its source, built>
WARN = -Wall -Wno-name-shadowing -Wno-missing-signatures

check: build/shows.h
	$(CC) -O1 -g -fsanitize=address,undefined -fno-sanitize-recover -Wall -Wno-unused-variable -Ibuild -Iboard/main -o build/check board/check.c board/main/player.c -lm
	cd build && ./check

build/shows.h: $(wildcard lights/*.hs)
	mkdir -p build
	ghc -O $(WARN) -ilights -outputdir build/o -o build/lights lights/Main.hs
	cd build && ./lights

# The same source through the small compiler: its output must be byte for byte the same.
mhs: build/shows.h
	mkdir -p build/mhs
	cd build/mhs && MHSDIR=$(MHSDIR) $(MHSDIR)/bin/mhs -i../../lights Main -olights && ./lights
	cmp build/shows.h build/mhs/shows.h
	cmp build/expected.txt build/mhs/expected.txt

# One frame of the preview's Halftone, by the slow reference: the board can't run it yet.
halftone:
	mkdir -p build
	ghc -O $(WARN) -ilights -outputdir build/halftone.o -o build/draw-halftone lights/DrawHalftone.hs
	./build/draw-halftone

clean:
	rm -rf build

.PHONY: check mhs halftone clean
