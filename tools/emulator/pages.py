#!/usr/bin/env python3
"""Opens WLED's own web pages in a browser, and fails if a script on one does. For after changing tools/webui.

    pages.py FLASH.BIN        (from build.sh; it's copied first, not changed)

BROWSER names the browser, which has to be a Chromium of some kind. If not set, it's the first of
chrome-headless-shell (the smallest), chromium and google-chrome that's installed.
It only loads the pages; it presses nothing.
"""
import os, re, shutil, subprocess, sys, tempfile
from controller import Controller

BROWSER = os.environ.get("BROWSER") or next(filter(shutil.which, ("chrome-headless-shell", "chromium", "google-chrome")), None)
# Chromium won't start as root with its sandbox on, and containers often run as root.
AS_ROOT = ["--no-sandbox"] if os.geteuid() == 0 else []
# Some of the pages fetch scripts and pictures from other sites. They don't get them here, so only WLED's own are run.
ONLY_WLED = ["--no-proxy-server", "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"]
PAGES = ["?sliders", "settings", "settings/wifi", "settings/leds", "settings/2D", "settings/ui", "settings/sync",
         "settings/time", "settings/sec", "settings/um", "update", "edit", "cpal.htm"]


def main(flash):
    failed = 0
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        with Controller(shutil.copy(flash, os.path.join(folder, "flash.bin"))) as wled:
            effects = [e for e in wled.json("/json/effects") if "RSVD" not in e]
            for page in PAGES:
                shown = subprocess.run(
                    [BROWSER, "--headless", *AS_ROOT, *ONLY_WLED, f"--user-data-dir={folder}/browser",
                     "--enable-logging=stderr", "--virtual-time-budget=4000", "--timeout=9000", "--dump-dom",
                     f"http://127.0.0.1:{wled.port}/{page}"], capture_output=True, text=True, timeout=60)
                if shown.returncode:
                    raise SystemExit(f"{BROWSER} failed:\n{shown.stderr[-3000:]}")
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
    if not BROWSER:
        raise SystemExit("No browser found. Set BROWSER.")
    sys.exit(1 if main(sys.argv[1]) else 0)
