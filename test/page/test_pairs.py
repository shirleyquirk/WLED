"""Does starting one thing while another is going leave the page in a mess?

    python3 test_pairs.py ../../source/index.html

Starts each long thing the page does, then presses each other control in the
middle of it. Afterwards the page must have no errors, no dead buttons, and
still be drawing. Then a controller that is full, deaf or lying, and a queue."""
import glob
import json
import os
import re
import sys

from playwright.sync_api import sync_playwright

from fake_wled import Wled

HERE = os.path.dirname(os.path.abspath(__file__))
CLOCK, TAKEDOWN, BALL = (os.path.join(HERE, "clips", c) for c in ("clock.mp4", "takedown.mp4", "ball.gif"))
SET = "([id, v]) => {const e = document.getElementById(id); e.value = v; for (const t of ['input', 'change']) e.dispatchEvent(new Event(t, {bubbles: true}))}"

PRESS = ["fire", "sea", "play", "noise", "flat", "wound", "negative", "faithful", "tape", "again", "keepOn", "preview",
         "tight", "roomy", "send", "blink", "byCamera", "bySliders", "line", "own", "another", "soft", "hard", "asGrid", "asTree", "over", "round", "#how [value=floyd]"]
SLIDE = {"mix": "50", "clump": "5", "off0a": "90", "budget": "20", "grid": "16", "blur": "30", "zoom": "150", "sh": "3"}

failed = False


def say(good, text):
    global failed
    failed |= not good
    print("ok  " if good else "FAIL", text, flush=True)


def text(page, id): return page.text_content("#" + id)


def ready(page):
    page.wait_for_function("!document.querySelector('.stick ~ *').inert", timeout=120000)


def start(page, what):
    if what == "recording": page.click("#tape")
    if what == "keeping": page.click("#keepOn")
    if what == "playing back":
        page.evaluate(SET, ["longest", "5"]); page.click("#tape"); page.wait_for_function("document.getElementById('tape').textContent === 'Record'"); page.wait_for_timeout(200)
    if what == "previewing": page.click("#preview")
    if what == "a video": page.set_input_files("#file", CLOCK)
    if what == "recording a video":
        page.set_input_files("#file", CLOCK); page.wait_for_function("document.getElementById('say').textContent.startsWith('Showing')"); page.click("#tape")
    if what == "a GIF": page.set_input_files("#file", BALL)


with sync_playwright() as play:
    browser = play.chromium.launch(channel="chrome" if "chrome" in sys.argv else None)

    def fresh(wled, before=""):
        page = browser.new_page(viewport={"width": 390, "height": 844})
        page.errors = []
        page.on("pageerror", lambda e: page.errors.append(str(e).split("\n")[0]))
        page.route("https://**", lambda r: r.abort())
        if before: page.add_init_script(before)
        page.goto(wled.url)
        page.wait_for_selector("#wound[aria-pressed=true]")
        page.wait_for_function("!document.getElementById('say').textContent.startsWith('Watching.')", timeout=30000)
        return page

    for what in "nothing", "recording", "keeping", "playing back", "previewing", "a video", "recording a video", "a GIF":
        bad = []
        page = fresh(Wled(sys.argv[1]))
        for press in PRESS + list(SLIDE):
            ready(page)
            if page.get_attribute("#wound", "aria-pressed") != "true": page.click("#wound")
            page.wait_for_timeout(60)
            page.wait_for_function("!/^(Watching|Opening)/.test(document.getElementById('say').textContent)", timeout=30000)
            if page.text_content("#play") == "Play": page.click("#play")
            start(page, what)
            page.wait_for_timeout(150)
            page.errors.clear()
            if press in SLIDE: page.evaluate(SET, [press, SLIDE[press]])
            else: page.evaluate("s => {const e = document.querySelector(s); if (e.offsetParent && !e.closest('[inert]') && !e.disabled) e.click()}", press if press.startswith("#") else "#" + press)
            page.wait_for_timeout(250)
            if page.errors: bad.append(f"{press}: {len(page.errors)} errors, {page.errors[0]}")
            ready(page)
            page.click("#fire")                       # always a way out
            page.wait_for_timeout(100)
            stale = page.evaluate("""() => [document.getElementById('keepOn').disabled && 'keepOn is dead',
                document.getElementById('tape').textContent !== 'Record' && 'still recording',
                /^Recording/.test(document.getElementById('keepSay').textContent) && 'says it is keeping',
                !document.getElementById('solo').hidden && 'still previewing'].filter(x => x)""")
            if stale: bad.append(f"{press}: {', '.join(stale)}")
        say(not bad, f"every control during {what}" + "".join("\n     " + b for b in bad))
        page.close()

    # A grid only gets looked at from elsewhere, so it mustn't forget.
    page = fresh(Wled(sys.argv[1]))
    seen = "() => +document.getElementById('say').textContent.replace(/[^0-9]/g, '')"
    before = page.evaluate(seen)
    for press in "round", "over": page.click("#" + press)
    page.evaluate(SET, ["zoom", "140"])
    page.wait_for_timeout(200)
    say(page.evaluate(seen) >= before, "laying the picture differently forgets nothing")
    page.close()

    # Controllers that misbehave.
    FETCH = "const real = window.fetch; window.fetch = (u, o) => {%s; return real(u, o)}"
    ANSWER = "return Promise.resolve(new Response(JSON.stringify(%s)))"
    for name, wled, before, want in (
            ("full", {}, FETCH % ("if (u === '/json/info') " + ANSWER % "{ver: '16.0.1', arch: 'esp32', fs: {t: 983, u: 880}}"), "room for"),
            ("losing files", {}, FETCH % ("if (u.startsWith('/edit')) " + ANSWER % "[]"), "not all of"),
            ("with no Image effect", {"effects": ("Solid",)}, "", "no Image effect"),
            ("busy at first", {}, "let n = 0; " + FETCH % "if (u === '/json/info' && n++ < 2) return Promise.resolve(new Response('', {status: 503}))", "blinking"),
            ("deaf", {}, "AbortSignal.timeout = ms => {const c = new AbortController(); setTimeout(() => c.abort(new DOMException('', 'TimeoutError')), 300); return c.signal}; "
                     + FETCH % "if (u === '/upload') return new Promise((_, no) => o.signal.addEventListener('abort', () => no(o.signal.reason)))", "no answer")):
        page = fresh(Wled(sys.argv[1], **wled), before)
        page.click("#blink")
        ready(page)
        said = text(page, "mapSay")
        say(want in said, f"a controller that is {name}: {said}")
        page.close()

    # A slow file must not replace a later one.
    page = fresh(Wled(sys.argv[1]), "const slow = File.prototype.arrayBuffer; File.prototype.arrayBuffer = async function () "
                 "{if (this.name.includes('takedown')) await new Promise(r => setTimeout(r, 1500)); return slow.call(this)}")
    page.set_input_files("#file", TAKEDOWN)
    page.wait_for_timeout(100)
    page.set_input_files("#file", CLOCK)
    page.wait_for_timeout(3000)
    size = page.evaluate("[document.getElementById('vid').videoWidth, document.getElementById('vid').videoHeight]")
    page.set_input_files("#file", TAKEDOWN)
    page.wait_for_timeout(3000)
    other = page.evaluate("[document.getElementById('vid').videoWidth, document.getElementById('vid').videoHeight]")
    say(size != other, f"a slow file, then a quick one: shows the quick one {size}, not {other}")
    page.close()

    # Several at once, two with the same name, and nothing else listening meanwhile.
    wled = Wled(sys.argv[1], effects=("Solid", "Image@!", "Dreambox@!"))
    page = fresh(wled)
    ball = open(BALL, "rb").read()
    page.set_input_files("#many", [{"name": n, "mimeType": "image/gif", "buffer": ball} for n in ("мяч.gif", "куб.gif", "ball")])
    page.wait_for_timeout(500)
    held = page.evaluate("document.getElementById('fire').closest('[inert]') !== null")
    ready(page)
    page.wait_for_timeout(300)
    names = sorted(n for n in wled.files if not n.endswith(".txt"))
    say(held and not page.errors and names == ["ball.drm", "ball.gif", "clip.drm", "clip.gif", "clip2.drm", "clip2.gif"], f"a queue: {names} {page.errors[:1]}")
    say("Its slider" in text(page, "jobSay"), "  " + text(page, "jobSay"))
    page.set_input_files("#many", [TAKEDOWN, CLOCK])
    page.wait_for_timeout(2500)
    page.click("#busyStop")
    page.wait_for_timeout(500)
    say("Stopped." in text(page, "jobSay") and not page.evaluate("document.getElementById('fire').closest('[inert]') !== null") and page.is_hidden("#busy"),
        "a queue, stopped: " + text(page, "jobSay"))
    browser.close()
sys.exit(failed)
