"""Does the speed slider slow things down and speed them up, without a judder?

    python3 test_speed.py ../../source/index.html"""
import os
import re
import sys

from playwright.sync_api import sync_playwright

from fake_wled import Wled

CLIPS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "clips")
SET = "([id, v]) => {const e = document.getElementById(id); e.value = v; for (const t of ['input', 'change']) e.dispatchEvent(new Event(t))}"
QUARTER, HALF, NORMAL, DOUBLE = "2", "4", "7", "10"
# How much the picture changes from each frame to the next.
WATCH = """n => new Promise(done => {
  const o = document.getElementById('out'), all = []; let old;
  window.drawn = () => {
    const d = o.getContext('2d').getImageData(0, 0, o.width, o.height).data;
    if (old) {let sum = 0; for (let i = 0; i < d.length; i += 4) sum += Math.abs(d[i] - old[i]) + Math.abs(d[i + 1] - old[i + 1]); all.push(sum / d.length)}
    old = d;
    if (all.length === n) {window.drawn = null; done(all)}
  }})"""
HOOK = "const every = window.setInterval; window.setInterval = (f, ms) => every(ms === 40 ? () => {f(); window.drawn && window.drawn()} : f, ms)"
failed = False


def say(good, text):
    global failed
    failed |= not good
    print("ok  " if good else "FAIL", text, flush=True)


with sync_playwright() as play:
    browser = play.chromium.launch(channel="chrome" if "chrome" in sys.argv else None)
    page = browser.new_page(viewport={"width": 390, "height": 844})
    page.on("pageerror", lambda e: say(False, str(e)))
    page.route("https://**", lambda r: r.abort())
    page.add_init_script(HOOK)
    page.goto(Wled(sys.argv[1]).url)
    page.wait_for_selector("#wound[aria-pressed=true]")
    page.click("#asGrid")
    page.wait_for_function("document.getElementById('say').textContent.startsWith('Cable')", timeout=60000)
    page.click("#how [value=none]")

    def change(speed):
        page.evaluate(SET, ["speed", speed])
        page.wait_for_timeout(800)
        moves = page.evaluate(WATCH, 80)
        moves = [m for m in moves if m] or [0]         # the grid is drawn every other time
        return sum(moves) / len(moves), max(moves), len(moves)

    normal, slow, fast = change(NORMAL), change(QUARTER), change(DOUBLE)
    say(0 < slow[0] < 0.6 * normal[0] and slow[1] < normal[1] and slow[2] >= 38, f"a dream at a quarter speed changes {slow[0]:.2f} a frame, at most {slow[1]:.2f}; at normal speed {normal[0]:.2f}, {normal[1]:.2f}; at double {fast[0]:.2f}, {fast[1]:.2f}")

    page.evaluate(SET, ["speed", DOUBLE])
    page.set_input_files("#file", os.path.join(CLIPS, "clock.mp4"))
    page.wait_for_timeout(1500)
    rate = "document.getElementById('vid').playbackRate"
    first = page.evaluate(rate)
    page.wait_for_timeout(11000)
    say(first == 1 and page.evaluate(rate) == 2, f"a video plays at {first}x while it's learnt from, then at {page.evaluate(rate)}x")
    page.evaluate(SET, ["speed", QUARTER])
    page.wait_for_timeout(200)
    say(page.evaluate(rate) == 0.25, f"and slowly at {page.evaluate(rate)}x")

    lengths = {}
    for name, speed in ("normal", NORMAL), ("half", HALF):
        page.set_input_files("#file", os.path.join(CLIPS, "ball.gif"))
        page.evaluate(SET, ["speed", speed])
        page.wait_for_timeout(1500)
        page.click("#tape")
        page.wait_for_function("document.getElementById('tape').textContent === 'Record'", timeout=90000)
        lengths[name] = float(re.search(r"([\d.]+) seconds", page.text_content("#tapeSay"))[1])
    say(1.7 < lengths["half"] / lengths["normal"] < 2.3, f"recorded once round: {lengths['normal']} seconds, and {lengths['half']} at half speed")
    browser.close()
sys.exit(failed)
