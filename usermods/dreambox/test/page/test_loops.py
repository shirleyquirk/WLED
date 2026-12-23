"""Record a loop, put it on the tree, open it again and dream from it.

    python3 test_loops.py ../../source/index.html"""
import sys

from playwright.sync_api import sync_playwright

from fake_wled import Wled

SET = "([id, v]) => {const e = document.getElementById(id); e.value = v; for (const t of ['input', 'change']) e.dispatchEvent(new Event(t))}"
failed = False


def say(good, text):
    global failed
    failed |= not good
    print("ok  " if good else "FAIL", text, flush=True)


with sync_playwright() as play:
    browser = play.chromium.launch(channel="chrome" if "chrome" in sys.argv else None)
    wled = Wled(sys.argv[1])
    wled.files["cat.gif"] = b"GIF89a nonsense"
    page = browser.new_page(viewport={"width": 390, "height": 844})
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.route("https://**", lambda r: r.abort())
    page.goto(wled.url)
    page.wait_for_selector("#wound[aria-pressed=true]")
    for shape in "soft", "hard":
        page.click("#" + shape)
        page.click("#fire")
        page.wait_for_function("document.getElementById('say').textContent.startsWith('Cable')", timeout=60000)
        page.evaluate(SET, ["longest", "5"])
        page.click("#tape")
        page.wait_for_function("document.getElementById('again').getAttribute('aria-pressed') === 'true'", timeout=60000)
        page.fill("#loop", shape)
        page.click("#putLoop")
        page.wait_for_selector(f"#saved button[value='{shape}.gif']", timeout=20000)
        page.click(f"#saved button[value='{shape}.gif']")
        page.wait_for_function("document.getElementById('say').textContent.startsWith('Showing')", timeout=30000)
        page.evaluate(SET, ["mix", "100"])
        page.wait_for_timeout(500)
        said = page.text_content("#say")
        say(said.startswith("Cable") and wled.states[-1]["seg"]["n"] == shape + ".gif", f"a loop of {shape} pixels, {len(wled.files[shape + '.gif']) // 1000} KB, opened again: {said}")
    page.click("#saved button[value='cat.gif']")
    page.wait_for_timeout(400)
    say("wasn't made by this page" in page.text_content("#tapeSay"), page.text_content("#tapeSay"))
    page.click("#flat")
    page.wait_for_timeout(300)
    say(page.get_attribute("#fire", "aria-pressed") == "true" and not errors, f"a flat panel goes back to fire {errors[:1]}")
    browser.close()
sys.exit(failed)
