# Needs ghc with containers and mtl, and Python with Pillow. Makes build/spots.gif and build/ball.gif.
pictures:
	mkdir -p build
	python3 draw.py lights
	ghc -O -Wall -Wno-name-shadowing -outputdir build/o -o build/draw Draw.hs
	./build/draw
	python3 draw.py spots
	python3 draw.py ball

clean:
	rm -rf build

.PHONY: pictures clean
