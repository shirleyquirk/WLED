"""Does the page keep the lights moving when WLED is slow to answer?

    python3 test_send.py ../../source/index.html

Stands in for WLED's WebSocket: every ping is answered in order, so many ms
later. Checks the frame rate, and that pieces are kept apart and few."""
import sys

from playwright.sync_api import sync_playwright

from fake_wled import Wled

SOCKET = """
  window.log = [];
  window.lag = %d;
  window.WebSocket = class {
    constructor() { this.readyState = 0; this.bufferedAmount = 0; setTimeout(() => { this.readyState = 1 }, 20) }
    send(m) {
      const t = performance.now();
      if (m !== 'p') return log.push({t, size: m.byteLength ?? m.length, last: new Uint8Array(m.buffer ?? m)[1] === 0x41});
      const piece = log[log.length - 1];
      setTimeout(() => { piece.heard = performance.now(); this.onmessage({data: 'pong'}) }, lag);
    }
    close() { this.readyState = 3 }
  };
"""

failed = False
wled = Wled(sys.argv[1])
with sync_playwright() as play:
    browser = play.chromium.launch()
    for lag, least in (5, 20), (40, 20), (80, 12), (150, 7):
        page = browser.new_page(viewport={"width": 390, "height": 844})
        page.route("https://**", lambda r: r.abort())
        page.add_init_script(SOCKET % lag)
        page.goto(wled.url)
        page.wait_for_selector("#wound[aria-pressed=true]")
        page.click("#send")
        page.wait_for_timeout(2500)
        page.evaluate("log.length = 0")
        page.wait_for_timeout(5000)
        log = page.evaluate("log")
        rate = sum(m["last"] for m in log) / 5
        apart = min(b["t"] - a["t"] for a, b in zip(log, log[1:]))
        ahead = max(sum(1 for a in log[:i + 1] if a.get("heard", 1e9) > b["t"]) for i, b in enumerate(log))
        good = rate >= least and apart >= 10 and ahead <= 3
        # Now it goes quiet for a while, and comes back.
        page.evaluate("lag = 1e9")
        page.wait_for_timeout(2500)
        page.evaluate("lag = %d" % lag)
        page.wait_for_timeout(2500)
        page.evaluate("log.length = 0")
        page.wait_for_timeout(1000)
        back = page.evaluate("log.length")
        good = good and back >= least
        failed |= not good
        print("ok  " if good else "FAIL", f"answers take {lag} ms: {rate:.0f} frames a second, {apart:.0f} ms apart, "
              f"{ahead} ahead, {back} pieces in a second after a silence |", page.inner_text("#air"), flush=True)
        page.close()
    browser.close()
sys.exit(failed)
