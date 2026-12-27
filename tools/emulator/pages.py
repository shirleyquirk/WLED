#!/usr/bin/env python3
"""Opens WLED's own web pages in Chrome, and fails if a script on one does. For after changing tools/webui.

    pages.py FLASH.BIN        (from build.sh; it's copied first, not changed)

CHROME names the browser, google-chrome if not set. It only loads the pages; it presses nothing.
"""
import os, re, shutil, subprocess, sys, tempfile
from controller import Controller

CHROME = os.environ.get("CHROME", "google-chrome")
PAGES = ["?sliders", "settings", "settings/wifi", "settings/leds", "settings/2D", "settings/ui", "settings/sync",
         "settings/time", "settings/sec", "settings/um", "update", "edit", "cpal.htm"]


def main(flash):
    failed = 0
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        with Controller(shutil.copy(flash, os.path.join(folder, "flash.bin"))) as wled:
            effects = [e for e in wled.json("/json/effects") if "RSVD" not in e]
            for page in PAGES:
                shown = subprocess.run(
                    [CHROME, "--headless", "--no-sandbox", "--disable-gpu", "--no-proxy-server", f"--user-data-dir={folder}/chrome",
                     "--enable-logging=stderr", "--virtual-time-budget=4000", "--timeout=9000", "--dump-dom",
                     f"http://127.0.0.1:{wled.port}/{page}"], capture_output=True, text=True, timeout=60)
                wrong = re.findall(r'CONSOLE.*?"(.*Uncaught.*?)"', shown.stderr)
                if len(shown.stdout) < 500:
                    wrong.append("nearly empty")
                if page == "?sliders":
                    listed = len(set(re.findall(r'onclick="setFX\((\d+)\)"', shown.stdout)))
                    if listed != len(effects):
                        wrong.append(f"it lists {listed} effects of {len(effects)}")
                failed += bool(wrong)
                print("FAIL" if wrong else "ok  ", "/" + page, *wrong[:3], flush=True)
    return failed


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    sys.exit(1 if main(sys.argv[1]) else 0)
