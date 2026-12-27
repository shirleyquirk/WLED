#!/usr/bin/env python3
"""Opens WLED's own web pages in a browser, and fails if a script on one does. For after changing tools/webui.

    pages.py FLASH.BIN [chromium|firefox|webkit ...]        (chromium if none is named)

FLASH.BIN is from build.sh, and is copied first, not changed. It only loads the pages; it presses nothing.
Needs Playwright: usermods/dreambox/test/page/requirements.txt, then `playwright install` with the browsers' names.
"""
import os, shutil, sys, tempfile
from playwright.sync_api import TimeoutError, sync_playwright
from controller import Controller

PAGES = ["", "?sliders", "settings", "settings/wifi", "settings/leds", "settings/2D", "settings/ui", "settings/sync",
         "settings/time", "settings/sec", "settings/um", "update", "edit", "cpal.htm"]


def check(context, site, path, effects):
    """Opens one page. Gives a list of what's wrong with it."""
    wrong = []
    page = context.new_page()
    page.on("pageerror", lambda error: wrong.append(str(error)))
    reply = page.goto(site + path, wait_until="networkidle")
    if not reply.ok:
        wrong.append(f"HTTP {reply.status}")
    if path == "?sliders":                            # the main page; a new controller shows a welcome at / instead
        rows = page.locator("#fxlist .lstI")          # it asks for these once it has loaded
        try:
            rows.nth(effects - 1).wait_for(state="attached", timeout=15000)
        except TimeoutError:
            pass
        if rows.count() != effects:
            wrong.append(f"it lists {rows.count()} effects of {effects}")
    page.close()
    return wrong


def main(flash, browsers):
    failed = 0
    with tempfile.TemporaryDirectory() as folder, sync_playwright() as playwright:
        with Controller(shutil.copy(flash, os.path.join(folder, "flash.bin"))) as wled:
            site = f"http://127.0.0.1:{wled.port}/"
            effects = sum("RSVD" not in name for name in wled.json("/json/effects"))
            for name in browsers:
                browser = getattr(playwright, name).launch(chromium_sandbox=True)      # Playwright turns it off if not told
                context = browser.new_context()
                # Some of the pages fetch scripts and pictures from other sites. Only WLED's own are to be tested.
                context.route(lambda url: not url.startswith(site), lambda route: route.abort())
                for path in PAGES:
                    wrong = check(context, site, path, effects)
                    failed += bool(wrong)
                    print("FAIL" if wrong else "ok  ", name, "/" + path, *wrong[:3], flush=True)
                browser.close()
    return failed


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    sys.exit(1 if main(sys.argv[1], sys.argv[2:] or ["chromium"]) else 0)
