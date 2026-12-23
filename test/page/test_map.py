"""Does the page itself work out where the lights are, from two videos?

    python3 ../../source/trees/simulate/tree.py 3 tree 0        # makes tree.npz, tree_0.webm
    python3 ../../source/trees/simulate/tree.py 3 tree 180      # the same tree from behind
    python3 test_map.py ../../source/index.html tree

The videos are 30 MB each, so they're made when wanted and not kept here. The two
real ones of the first tree were left out, being of somebody's home; what was read
from them is in source/trees/first."""
import sys

import numpy as np
from playwright.sync_api import sync_playwright

from fake_wled import Wled

page_file, tree = sys.argv[1:3]
truth = np.load(tree + ".npz")
wled = Wled(page_file)
with sync_playwright() as play:
    browser = play.chromium.launch()
    page = browser.new_page(viewport={"width": 390, "height": 844})
    page.on("pageerror", lambda e: print("ERROR", e))
    page.route("https://**", lambda r: r.abort())
    page.goto(wled.url)
    page.wait_for_selector("#wound[aria-pressed=true]")
    good = True
    for side, angle in ("#filmFront", 0), ("#filmBack", 180):
        page.set_input_files(side, f"{tree}_{angle}.webm")
        page.wait_for_function("/^(Read |Only|There|This browser)/.test(document.getElementById('mapSay').textContent)", timeout=300000)
        page.wait_for_function("!document.querySelector('.stick ~ *').inert", timeout=30000)
        print(page.text_content("#mapSay"))
        if "tree-map.txt" not in wled.files:
            good = False
            continue
        lights = np.array([int(v) for v in wled.files["tree-map.txt"].decode().split(",")][1:]).reshape(900, 4)
        on, place = truth["on"], truth["pos"]
        both = on & (lights[:, 0] > 0)
        off = np.degrees((2 * np.pi * lights[:, 1] / 1e4 - np.arctan2(place[:, 0], place[:, 2]) + np.pi) % (2 * np.pi) - np.pi)
        typical = np.median(abs(off[both]))
        ok = typical < 10 and both.sum() > 0.9 * on.sum()
        good &= ok
        print("ok  " if ok else "FAIL", f"{both.sum()} of {on.sum()} lights placed, typically {typical:.1f} degrees out", flush=True)
    browser.close()
sys.exit(not good)
