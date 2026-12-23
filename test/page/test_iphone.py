"""Opens the test clips again and again in Safari on a simulated iPhone.

  python3 test_iphone.py PAGE.html [ROUNDS]        on a Mac with Xcode

It can't press the photo picker, so it hands the page a file directly.
"""
import sys, time
from selenium import webdriver
from fake_wled import Wled

PICK = """
const [clip, done] = arguments;
fetch('/clips/' + clip).then(r => r.blob()).then(b => {
  const d = new DataTransfer(), i = document.getElementById('file');
  d.items.add(new File([b], clip, {type: clip.endsWith('gif') ? 'image/gif' : 'video/mp4'}));
  i.files = d.files; i.dispatchEvent(new Event('change')); done('')}, e => done(String(e)))"""
LOOK = "return [document.getElementById('say').textContent, document.getElementById('out').toDataURL()]"

options = webdriver.SafariOptions()
options.set_capability("platformName", "iOS")
options.set_capability("safari:useSimulator", True)
driver = webdriver.Safari(options=options)
driver.set_script_timeout(20)
failed = tried = 0
try:
    print(driver.capabilities.get("safari:deviceName"), "iOS", driver.capabilities.get("safari:platformVersion"), driver.capabilities.get("browserVersion"))
    for round in range(int(sys.argv[2]) if len(sys.argv) > 2 else 5):
        driver.get(Wled(sys.argv[1]).url)
        time.sleep(2)
        for clip in ("clock.mp4", "takedown.mp4", "clock.mp4", "ball.gif", "clock.mp4"):
            trouble = driver.execute_async_script(PICK, clip)
            began, moved, was = time.time(), 0, None
            while time.time() - began < 20 and moved < 4:
                time.sleep(.3)
                said, now = driver.execute_script(LOOK)
                moved = moved + 1 if said.startswith("Showing") and now != was else 0
                was = now
            tried += 1
            good = moved >= 4
            failed += not good
            print(f"{'ok  ' if good else 'FAIL'} round {round + 1}, {clip}, {time.time() - began:.1f} s {trouble}{'' if good else said}", flush=True)
finally:
    driver.quit()
print(f"{failed} of {tried} failed")
sys.exit(bool(failed))
