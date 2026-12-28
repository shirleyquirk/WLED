# Needs ghc and gcc. MicroHs is optional: make mhs MHSDIR=<its source, built>
WARN = -Wall -Wno-name-shadowing -Wno-missing-signatures

check: build/programs.h
	$(CC) -O1 -g -fsanitize=address,undefined -fno-sanitize-recover -Wall -Wno-unused-variable -Ibuild -Iboard/main -o build/check board/check.c board/main/player.c -lm
	cd build && ./check

build/programs.h: $(wildcard lights/*.hs)
	mkdir -p build
	ghc -O $(WARN) -ilights -outputdir build/o -o build/lights lights/Main.hs
	cd build && ./lights

# The same source through the small compiler: its output must be byte for byte the same.
mhs: build/programs.h
	mkdir -p build/mhs
	cd build/mhs && MHSDIR=$(MHSDIR) $(MHSDIR)/bin/mhs -i../../lights Main -olights && ./lights
	cmp build/programs.h build/mhs/programs.h
	cmp build/expected.txt build/mhs/expected.txt

clean:
	rm -rf build

.PHONY: check mhs clean
