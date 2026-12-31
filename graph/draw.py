"""Where the lights are, for Draw.hs; then a GIF of each patch. Needs Pillow."""
import json, sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

here = Path(__file__).parent
tree = here / "../usermods/dreambox/source/trees/first/tree-layout.json"
SIDE, GAP, TOP = 300, 14, 34
SHOWN = {"spots": [("picture", "a grid, 12 x 12"), ("coarse", "dithered"), ("look", "circles, seen by the lights")],
         "ball": [("draw", "the circle, drawn 24 x 24"), ("lighten", "with its trail"), ("over", "both, seen by the lights")]}
WHERE = {"spots": {"picture": "fill", "coarse": "diffuse"}}


def places():
    layout = json.loads(tree.read_text())
    lit = [(l["x"] / layout["high"], l["z"] / layout["high"]) for l in layout["lights"] if l["on"]]
    far = max(max(abs(x), abs(y)) for x, y in lit)
    return [(0.95 * x / far, 0.95 * y / far) for x, y in lit]


def panel(draw, left, wide, high, values):
    colours = [tuple(values[i:i + 3]) for i in range(0, len(values), 3)]
    box = (left, TOP, left + SIDE, TOP + SIDE)
    draw.rectangle(box, fill=(14, 14, 18))
    if wide:
        for i, c in enumerate(colours):
            x, y = i % wide, high - 1 - i // wide
            draw.rectangle((left + x * SIDE // wide, TOP + y * SIDE // high, left + (x + 1) * SIDE // wide - 1, TOP + (y + 1) * SIDE // high - 1), fill=c)
    else:
        for (x, y), c in zip(places(), colours):
            u, v = left + (x + 1) / 2 * SIDE, TOP + (1 - y) / 2 * SIDE
            draw.ellipse((u - 3, v - 3, u + 3, v + 3), fill=c)


def gif(name):
    titles = {t: w for w, t in (l.split() for l in (here / f"build/{name}.nodes").read_text().splitlines())}
    font = ImageFont.load_default(15)
    frames, rows = [], {}
    for line in (here / f"build/{name}.frames").read_text().splitlines():
        if line != "end":
            wire, *rest = line.split()
            rows[wire] = list(map(int, rest))
            continue
        shown = SHOWN.get(name) or [(list(titles)[-1], "seen by the lights")]
        im = Image.new("RGB", (len(shown) * (SIDE + GAP) + GAP, TOP + SIDE + GAP), (30, 30, 36))
        draw = ImageDraw.Draw(im)
        for k, (node, label) in enumerate(shown):
            wide, high, *values = rows[titles[WHERE.get(name, {}).get(node, node)]]
            left = GAP + k * (SIDE + GAP)
            draw.text((left, 9), label, fill=(225, 225, 230), font=font)
            panel(draw, left, wide, high, values)
        frames.append(im)
    frames[0].save(here / f"build/{name}.gif", save_all=True, append_images=frames[1:], duration=80, loop=0)


if sys.argv[1] == "lights":
    (here / "build/lights.txt").write_text("".join(f"{x} {y}\n" for x, y in places()))
else:
    gif(sys.argv[1])
