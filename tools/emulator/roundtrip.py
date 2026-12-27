#!/usr/bin/env python3
"""Stock WLED, to ours, and back to stock, by the update page, on one emulated controller. Nothing stored may be lost.

    roundtrip.py --stock DIR --ours DIR [--official-bin FILE] [--ours-bin FILE] [--file FILE ...]

The folders come from build.sh. The emulated builds differ from the real ones only in their network, but they do differ.
So the real files are checked too: official WLED must accept ours, ours must accept the official one, and each must land
whole in the slot that starts next. They can't be started here, as they stop at the Wi-Fi chip.
"""
import argparse, atexit, copy, json, os, re, shutil, signal, struct, sys, tempfile, time
from controller import CHOICE, SLOTS, Controller, holds

BACKUP = "bkp.cfg.json"                               # WLED's copy of the settings before the last change

# Something other than the default in every part of the settings. Changing the
# network's own would cut us off, so those have only names and passwords.
SETTINGS = {
    "id": {"mdns": "round-trip", "name": "Round trip", "inv": "Tree", "sui": True},
    "nw": {"ins": [{"ssid": "Some network"}]},
    "ap": {"ssid": "Round trip AP", "chan": 11, "behav": 1},
    "wifi": {"sleep": True, "txpwr": 60},
    "hw": {
        "led": {"total": 900, "maxpwr": 4000, "fps": 37, "ins": [
            {"start": 0, "len": 300, "pin": [4], "order": 1, "rev": False, "skip": 0, "type": 22, "maxpwr": 1500, "ledma": 35},
            {"start": 300, "len": 300, "pin": [5], "order": 1, "rev": True, "skip": 0, "type": 22, "maxpwr": 1500, "ledma": 35},
            {"start": 600, "len": 300, "pin": [13], "order": 2, "rev": False, "skip": 1, "type": 22, "maxpwr": 1000, "ledma": 35}]},
        "btn": {"max": 32, "pull": True, "tt": 40, "ins": [{"type": 3, "pin": [0], "macros": [1, 2, 0]}]},
        "relay": {"pin": 2, "rev": True, "odrain": False},
    },
    "light": {"scale-bri": 90, "aseg": True, "gc": {"bri": 1, "col": 2.6, "val": 2.6}, "tr": {"dur": 12, "rpc": 9, "hrp": False},
              "nl": {"mode": 2, "dur": 45, "tbri": 10, "macro": 1}},
    "def": {"ps": 1, "on": True, "bri": 77},
    "if": {"sync": {"port0": 21330, "recv": {"bri": False, "grp": 3}, "send": {"en": True, "grp": 5}},
           "nodes": {"list": False, "bcast": False},
           "live": {"port": 5569, "timeout": 40, "offset": 2, "dmx": {"uni": 3, "addr": 7}},
           "mqtt": {"en": False, "broker": "broker.example", "port": 1884, "user": "someone", "topics": {"device": "tree/one", "group": "tree/all"}},
           "ntp": {"en": True, "host": "time.example", "tz": 1, "offset": 60, "ampm": True, "ln": 1.5, "lt": 51.5}},
    "ol": {"clock": 0, "min": 3, "max": 25},
    "timers": {"ins": [{"en": 1, "hour": 18, "min": 30, "macro": 1, "dow": 127, "start": {"mon": 12, "day": 1}, "end": {"mon": 12, "day": 31}}]},
    "ota": {"same-subnet": False},
    "um": {"AudioReactive": {"config": {"squelch": 17, "gain": 43, "AGC": 1}, "frequency": {"scale": 2}}},
}
# WLED takes passwords with the settings, but keeps them in a file of their own and never gives them back.
PASSWORDS = {
    "nw": {"ins": [{"ssid": "Some network", "psk": "wifi-password"}]}, "ap": {"psk": "ap-password"}, "if": {"mqtt": {"psk": "mqtt-password"}},
    "ota": {"psk": "ota-password", "lock": False, "lock-wifi": True, "aota": False},
}
STORED_PASSWORDS = {
    "nw": {"ins": [{"psk": "wifi-password"}]}, "ap": {"psk": "ap-password"}, "if": {"mqtt": {"psk": "mqtt-password"}, "hue": {"key": "api"}},
    "pin": "", "ota": {"pwd": "ota-password", "lock": False, "lock-wifi": True, "aota": False},
}
PRESETS = {
    "0": {},
    "1": {"n": "Start with this", "on": True, "bri": 99, "transition": 0, "mainseg": 0, "seg": [
        {"id": 0, "start": 0, "stop": 450, "n": "low", "fx": 9, "sx": 40, "ix": 200, "pal": 6, "col": [[255, 0, 0], [0, 255, 0], [0, 0, 255]]},
        {"id": 1, "start": 450, "stop": 900, "n": "high", "fx": 0, "col": [[1, 2, 3], [4, 5, 6], [7, 8, 9]]},
        {"id": 2, "stop": 0}]},
    "2": {"n": "Evening", "playlist": {"ps": [1, 3], "dur": [50, 70], "transition": [7, 7], "repeat": 0, "end": 0, "r": True}},
    "3": {"n": "Naïve name", "ql": "3", "win": "A=20&FX=0"},
}
failures = 0


def expect(good, what):
    global failures
    failures += not good
    print(f"  {'ok ' if good else 'BAD'} {what}", flush=True)


def differences(a, b, at=""):
    if isinstance(a, dict) and isinstance(b, dict):
        return [d for key in sorted(a.keys() | b.keys()) for d in differences(a.get(key, "nothing"), b.get(key, "nothing"), f"{at}.{key}")]
    if isinstance(a, list) and isinstance(b, list) and len(a) == len(b):
        return [d for i in range(len(a)) for d in differences(a[i], b[i], f"{at}[{i}]")]
    return [] if a == b else [f"{at.lstrip('.')}: {a!r} became {b!r}"]


def readable(stored):
    """Passwords have no business in a log, even pretend ones."""
    return stored if not stored.startswith("wsec") else stored.split(":")[0] + " changed"


def same(before, after, what):
    """Every stored file, but WLED's own backup."""
    wrong = []
    for name in sorted((before.keys() | after.keys()) - {BACKUP}):
        if name not in after or name not in before:
            wrong.append(f"{name} {'appeared' if name in after else 'is gone'}")
        elif name.endswith(".json"):
            wrong += [readable(f"{name} {d}") for d in differences(json.loads(before[name]), json.loads(after[name]))]
        elif before[name] != after[name]:
            wrong.append(f"{name} changed")
    expect(not wrong, f"{what}: {len(before.keys() - {BACKUP})} files the same")
    for each in wrong[:20]:
        print("        " + each)


def missing(want, got, at=""):
    """What we asked for that isn't there."""
    if isinstance(want, dict):
        return [m for key, value in want.items()
                for m in (missing(value, got[key], f"{at}.{key}") if isinstance(got, dict) and key in got else [f"{at}.{key}"])]
    if isinstance(want, list) and isinstance(got, list) and len(want) <= len(got):
        return [m for i, value in enumerate(want) for m in missing(value, got[i], f"{at}[{i}]")]
    close = isinstance(want, float) and isinstance(got, (int, float)) and abs(want - got) < 0.01
    return [] if want == got or close else [f"{at}: wanted {want!r}, got {got!r}"]


def showing(wled):
    """What it's doing, without the parts that change by themselves."""
    state = wled.json("/json/state")
    return {"on": state["on"], "bri": state["bri"], "ps": state["ps"],
            "seg": [{key: s.get(key) for key in ("id", "start", "stop", "n", "fx", "sx", "ix", "pal", "col")} for s in state["seg"]]}


def next_slot(flash):
    """Which slot the bootloader will start: the higher of two counters decides."""
    with open(flash, "rb") as f:
        f.seek(CHOICE)
        data = f.read(0x2000)
    counts = [struct.unpack("<I", data[at:at + 4])[0] for at in (0, 0x1000)]
    return (max((c for c in counts if c != 0xFFFFFFFF), default=1) - 1) % 2


def accepts(flash, before, firmware, what):
    """Send a real build to a copy of this controller. It can't be started here, so look at the flash."""
    trial = flash + ".trial"
    shutil.copy(flash, trial)
    with open(firmware, "rb") as f:
        data = f.read()
    with Controller(trial) as wled:
        reply = wled.post_file("/update", "update", os.path.basename(firmware), data)
        time.sleep(0.5)
    with open(trial, "rb") as f:
        f.seek(SLOTS[next_slot(trial)])
        landed = f.read(len(data)) == data
    expect("Update successful" in reply and landed, what)
    if "Update successful" not in reply:
        print("        it said: " + re.sub(r"<[^>]*>|\s+", " ", reply)[-300:])
    # Then have it start the old firmware again, to read the files.
    with open(flash, "rb") as old, open(trial, "r+b") as f:
        old.seek(CHOICE)
        f.seek(CHOICE)
        f.write(old.read(0x2000))
    with Controller(trial) as wled:
        same(before, wled.files(), "that leaves the files alone")
    os.remove(trial)


def main():
    ask = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ask.add_argument("--stock", required=True)
    ask.add_argument("--ours", required=True)
    ask.add_argument("--official-bin")
    ask.add_argument("--ours-bin")
    ask.add_argument("--file", action="append", default=[], help="put this on the controller too")
    args = ask.parse_args()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit("Stopped"))    # so the emulator stops too
    work = tempfile.mkdtemp()
    atexit.register(shutil.rmtree, work)
    flash = work + "/flash.bin"
    shutil.copy(args.stock + "/flash.bin", flash)

    print("Stock, set up")
    with Controller(flash) as wled:
        fresh = wled.json("/json/cfg")
        wled.json("/json/cfg", PASSWORDS)
        time.sleep(3)
        wled.json("/json/cfg", SETTINGS)
        time.sleep(3)
        wled.upload("presets.json", json.dumps(PRESETS, ensure_ascii=False).encode())
        wled.upload("ledmap1.json", b'{"n":"backwards","map":[%s]}' % b",".join(b"%d" % i for i in reversed(range(900))))
        wled.upload("palette0.json", b'{"palette":[0,"ff0000",128,"00ff00",255,"0000ff"]}')
        for path in args.file:
            with open(path, "rb") as f:
                wled.upload(os.path.basename(path), f.read())
        time.sleep(2)
    with Controller(flash) as wled:                   # from cold, so it's only what was stored
        time.sleep(4)
        stock_settings, stock_shows, stock_effects = wled.json("/json/cfg"), showing(wled), wled.json("/json/effects")
        version, before = wled.json("/json/info")["ver"], wled.files()
    lost = missing(SETTINGS, stock_settings)
    expect(not lost, f"WLED {version} took the settings, {len(differences(fresh, stock_settings))} of them not the default")
    for each in lost[:20]:
        print("        " + each)
    expect(stock_shows["ps"] == 1 and len(stock_shows["seg"]) == 2, "starts with its preset")
    expect("wsec.json" in before and json.loads(before["wsec.json"]) == STORED_PASSWORDS,
           "has the passwords")
    if args.ours_bin:
        accepts(flash, before, args.ours_bin, "takes our real firmware, whole, to start next")

    print("To ours")
    with Controller(flash) as wled:
        info = wled.update(args.ours + "/firmware.bin")
        expect(info["ver"] and holds(flash, args.ours + "/firmware.bin"), f"updated, says it's {info['ver']}")
        time.sleep(4)
        ours_effects = wled.json("/json/effects")
        new = [e for e in ours_effects if e not in stock_effects]
        expect(ours_effects != stock_effects, f"it's ours: it has {', '.join(new)}")
        wrong = differences(stock_settings, wled.json("/json/cfg"))
        expect(not wrong, "in use: every setting the same")
        for each in wrong[:20]:
            print("        " + each)
        wrong = differences(stock_shows, showing(wled))
        expect(not wrong, "shows the same")
        for each in wrong[:20]:
            print("        " + each)
        same(before, wled.files(), "stored")

    print("Used, with what only ours has")
    with Controller(flash) as wled:
        time.sleep(3)
        wled.json("/json/state", {"seg": [{"id": 0, "fx": ours_effects.index(new[0])}], "transition": 0})
        time.sleep(2)
        wled.json("/json/state", {"psave": 4, "n": "Only in ours", "ib": True, "sb": True})
        time.sleep(3)
        # So ours writes the settings. Without fps, WLED puts that back to 42, stock WLED too.
        wled.json("/json/cfg", {"id": {"name": "Renamed by ours"}, "def": {"ps": 4}, "hw": {"led": {"fps": SETTINGS["hw"]["led"]["fps"]}}})
        time.sleep(3)
    with Controller(flash) as wled:
        time.sleep(4)
        ours_settings, ours_shows, before = wled.json("/json/cfg"), showing(wled), wled.files()
    want = copy.deepcopy(stock_settings)
    want["id"]["name"], want["def"]["ps"] = "Renamed by ours", 4
    wrong = differences(want, ours_settings)
    expect(not wrong, "written again by ours: only the two changes")
    for each in wrong[:20]:
        print("        " + each)
    expect(ours_shows["ps"] == 4 and ours_shows["seg"][0]["fx"] == ours_effects.index(new[0]), f"starts with a preset of {new[0]}")
    if args.official_bin:
        accepts(flash, before, args.official_bin, "takes the official firmware, whole, to start next")

    print("Back to stock")
    with Controller(flash) as wled:
        info = wled.update(args.stock + "/firmware.bin")
        expect(wled.json("/json/effects") == stock_effects, f"updated, and it's stock {info['ver']}")
        time.sleep(4)
        wrong = differences(ours_settings, wled.json("/json/cfg"))
        expect(not wrong, "in use: every setting the same")
        for each in wrong[:20]:
            print("        " + each)
        shows = showing(wled)
        expect(shows["on"] and len(shows["seg"]) == 2, f"copes with the preset only ours can show: effect {shows['seg'][0]['fx']} instead")
        wled.json("/json/state", {"ps": 1, "transition": 0})
        time.sleep(3)
        wrong = differences(stock_shows, showing(wled))
        expect(not wrong, "its own preset shows as at the start")
        for each in wrong[:20]:
            print("        " + each)
        crashed = wled.log.count(b"Guru Meditation") + wled.log.count(b"abort() was called")
        expect(not crashed, "no crash")
        same(before, wled.files(), "stored")
    print(f"{failures} BAD" if failures else "All good")
    return failures != 0


if __name__ == "__main__":
    sys.exit(main())
