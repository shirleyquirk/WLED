"""Do videos open, whatever the browser does to them?

  python3 test_page.py PAGE.html [chromium|chrome|webkit ...]

A phone once stuck at "Waiting for the video" about half the time, and we never
caught it in the act. So this is a browser that misbehaves on purpose, in every
way we could think of. Needs Playwright, and a browser that can play H.264.
"""
import itertools, os, sys, time
from playwright.sync_api import sync_playwright
from fake_wled import Wled

ONLY = os.environ.get("ONLY", "")   # part of a kind's name, to run just that
HERE = os.path.dirname(os.path.abspath(__file__))
CLIPS = {n: os.path.join(HERE, "clips", n) for n in ("clock.mp4", "takedown.mp4", "ball.gif")}

# Each changes how the page's own player behaves. `play` is the real one.
SPITE = """(() => {
  const P = HTMLMediaElement.prototype, play = P.play, no = n => Promise.reject(new DOMException('no', n));
  let asked = 0, tapped = false, seed = +('%s'.split(' ')[1]) || 1;
  for (const e of ['click', 'touchend']) addEventListener(e, () => tapped = true, true);
  P.play = function () {
    asked++;
    const kind = '%s';
    if (kind.startsWith('flaky')) {                 // half the time, something or other
      seed = seed * 16807 % 2147483647;
      const luck = seed % 8;
      if (luck === 0) return new Promise(() => {});
      if (luck === 1) return no('AbortError');
      if (luck === 2) return no('NotAllowedError');
      if (luck === 3) setTimeout(() => this.pause(), 40 + seed % 400);
    }
    if (kind === 'forgets the first') { if (asked === 1) return new Promise(() => {}); }
    if (kind === 'aborts three times') { if (asked <= 3) return no('AbortError'); }
    if (kind === 'wants a tap') { if (!tapped) return no('NotAllowedError'); }
    if (kind === 'pauses by itself') { if (asked <= 2) setTimeout(() => this.pause(), 60); }
    if (kind === 'plays but stands still') {
      if (asked === 1) { this.defaultPlaybackRate = 0; this.playbackRate = 0; }
      else { this.defaultPlaybackRate = 1; this.playbackRate = 1; } }
    return play.call(this);
  };
  if ('%s' === 'fails, then works') {
    const d = Object.getOwnPropertyDescriptor(P, 'src'), e = Object.getOwnPropertyDescriptor(P, 'error');
    let bad = 0, last = '';
    Object.defineProperty(P, 'src', {get() { return d.get.call(this) }, set(v) {
      if (v !== last) { last = v; bad = 1; setTimeout(() => this.dispatchEvent(new Event('error')), 50) } else bad = 0;
      d.set.call(this, v) }});
    Object.defineProperty(P, 'error', {get() { return bad ? {code: 4} : e.get.call(this) }});
  }
  if ('%s' === 'one frame, then black') {
    const C = CanvasRenderingContext2D.prototype, draw = C.drawImage, d = Object.getOwnPropertyDescriptor(P, 'src');
    let opened = {}, shown = 0;
    Object.defineProperty(P, 'src', {get() { return d.get.call(this) },
      set(v) { opened[v] = (opened[v] || 0) + 1; shown = 0; d.set.call(this, v) }});
    C.drawImage = function (v, ...a) {
      if (v.tagName !== 'VIDEO' || opened[v.src] > 1 || shown++ < 3) return draw.call(this, v, ...a);
      this.fillStyle = '#000'; this.fillRect(0, 0, this.canvas.width, this.canvas.height) };
  }
  if ('%s' === 'loads nothing unasked') {
    const d = Object.getOwnPropertyDescriptor(P, 'readyState');
    Object.defineProperty(P, 'readyState', {get() { return asked ? d.get.call(this) : Math.min(1, d.get.call(this)) }});
  }
})()"""
KINDS = ["behaves", "forgets the first", "aborts three times", "pauses by itself", "loads nothing unasked",
         "plays but stands still", "fails, then works", "one frame, then black", "wants a tap",
         "flaky 11", "flaky 22", "flaky 33", "flaky 44"]


def check(page, clip, tap, patience=14):
    """Pick a clip, and see that the panel really moves."""
    page.set_input_files("#file", CLIPS[clip])
    look = "document.getElementById('out').toDataURL()"
    end, moved, was = time.time() + patience, 0, None
    while time.time() < end:
        if tap: page.click("#panel", force=True)
        page.wait_for_timeout(300)
        said, now = page.inner_text("#say"), page.evaluate(look)
        moved = moved + 1 if said.startswith("Showing") and now != was else 0
        was = now
        if moved >= 4: return None
    return f'stuck: "{page.inner_text("#say")}"'


def main():
    page_file, browsers = sys.argv[1], sys.argv[2:] or ["chromium"]
    failed = 0
    with sync_playwright() as p:
        for name in browsers:
            browser = p.chromium.launch(channel="chrome") if name == "chrome" else getattr(p, name).launch()
            for kind, shape in itertools.product([k for k in KINDS if not ONLY or ONLY in k], ("tree", "flat")):
                wled = Wled(page_file)
                context = browser.new_context(viewport={"width": 390, "height": 844})
                context.route("https://**", lambda r: r.abort())
                page = context.new_page()
                errors = []
                page.on("pageerror", lambda e: errors.append(str(e)))
                page.add_init_script(SPITE.replace('%s', kind))
                page.goto(wled.url)
                page.wait_for_selector("#wound[aria-pressed=true]")
                if shape == "flat": page.click("#flat")
                # One after another, both ways round: some only fail second.
                for clip in ("clock.mp4", "takedown.mp4", "clock.mp4", "ball.gif", "clock.mp4"):
                    bad = check(page, clip, kind == "wants a tap") or (errors and errors[0])
                    if bad:
                        failed += 1
                        print(f"FAIL {name}, {kind}, {shape}, {clip}: {bad}", flush=True)
                        break
                else: print(f"ok   {name}, {kind}, {shape}", flush=True)
                context.close()

            # Picked while Fire is still sliding itself towards dreaming.
            wled = Wled(page_file)
            page = browser.new_page()
            page.route("https://**", lambda r: r.abort())
            page.goto(wled.url)
            page.wait_for_function("+document.getElementById('mix').value > 4", timeout=60000)
            bad = check(page, "clock.mp4", False)
            page.wait_for_timeout(4000)
            bad = bad or (page.input_value("#mix") != "0" and "the slider kept sliding")
            print(f"{'FAIL' if bad else 'ok  '} {name}, picked mid-slide {bad or ''}")
            failed += bool(bad)

            # And one tap leaves it on the controller.
            page.click("#keepOn")
            page.wait_for_function("/by itself|big|got/.test(document.getElementById('keepSay').textContent)", timeout=60000)
            bad = not wled.files.get("kept.gif", b"").startswith(b"GIF89a") or wled.states[-1]["seg"]["n"] != "kept.gif"
            print(f"{'FAIL' if bad else 'ok  '} {name}, kept without the phone")
            failed += bool(bad)
            browser.close()
    sys.exit(f"{failed} failed" if failed else 0)


main()
