# Needs ghc with containers, mtl, bytestring and text, and Python with Pillow. Makes build/spots.gif and build/ball.gif.
GHC = ghc -O -Wall -Wno-name-shadowing -Wno-incomplete-record-updates

pictures:
	$(MAKE) picture of=spots
	$(MAKE) picture of=ball

# One patch from Guide.hs: `make picture of=mine` makes build/mine.gif.
picture: build/lights.txt
	$(GHC) -outputdir build/o -o build/draw Draw.hs
	./build/draw $(of)
	python3 draw.py $(of)

# The same picture both ways, and how much work each way is.
check: build/lights.txt
	$(GHC) -outputdir build/count.o -o build/count Count.hs
	./build/count

# What a board would be sent: checks it on every patch, or lists one with `make sent of=spots`.
sent: build/lights.txt
	$(GHC) -outputdir build/sent.o -o build/sent Sent.hs
	./build/sent $(of)

build/lights.txt: draw.py
	mkdir -p build
	python3 draw.py lights

clean:
	rm -rf build

.PHONY: pictures picture check sent clean
