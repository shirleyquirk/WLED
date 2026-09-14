# Security and privacy audit

Scope: what this firmware exposes on the network, what it contacts outside the local
network, and what it reports about itself. Audited against `main` at `6d16dc2`. Line
references are to that commit.

Read this as "what the code does", not as a list of vulnerabilities. Most of it is
deliberate design for a LAN appliance. The parts worth knowing are flagged.

---

## 1. Does it report usage data?

**Yes, but not from the device, and not without asking.** The firmware itself never
phones home — `grep` for `usage.wled.me`,
`locate.wled.me`, `download.wled.me` and `api.github.com` across `wled00/*.cpp|h`
returns nothing, and there is no HTTP client in the firmware at all (no `HTTPClient`,
no `WiFiClient`, only `AsyncClient` used for the Hue bridge on the LAN).

The reporting lives in the **web UI**, which means it runs **in your browser**, from
your machine, when you open the WLED page.

**Endpoint:** `POST https://usage.wled.me/api/usage/upgrade` (`data/index.js:3549`)

**When:** `checkVersionUpgrade()` runs on every UI load (`index.js:684`). It reads
`/version-info.json` off the device and compares the stored version with the running
one. It only proceeds when the version has **changed** (or on first install).

**Consent:** three states stored in `/version-info.json` on the device filesystem:
- default: a prompt is shown, nothing is sent unless you accept
- `alwaysReport`: sends automatically on every future version change
- `neverAsk`: returns immediately, never prompts, never sends

So a fresh device sends nothing until someone opens the UI *and* accepts a prompt.

**What it sends** (`index.js:3462-3555`): `deviceId`, current and previous version,
release name, chip, bootloader SHA-256, brand/product/repo, flash size, filesystem
used/total, LED count, matrix dimensions, bus count and types, LED feature flags
(rgbw, cct, abl, gamma, …), peripherals present (relay, buttons, ethernet, dmx-input,
ir-remote), button count, enabled integrations (hue, mqtt, alexa, wled-sync, esp-now),
usermod list, IR remote type, PSRAM size.

No SSID, no IP, no MAC, no location, no credentials. But note it is a fairly detailed
hardware and configuration fingerprint, and it is sent **from your browser's IP**.

**`deviceId` is a salted hash, not the MAC** (`util.cpp:1548`, `:1477`). A 64-bit
fingerprint is built from the factory MAC XOR'd with flash size, chip model/revision
and — on ESP32 — ADC calibration constants, then SHA-1'd twice. The comment in the
source is candid that this is anti-rainbow-table, not anonymity: it is stable across a
full flash erase, so it is a **permanent unique device identifier**. Whether that is
"anonymous" depends on whether you consider a stable per-device ID anonymous.

**Two other outbound calls, both browser-side and both user-initiated:**
- `data/update.htm:37,92` — `api.github.com/repos/<repo>/releases/latest` to check for
  firmware updates, download rewritten through `download.wled.me`. Runs when you open
  the update page.
- `data/settings_time.htm:356` — opens `locate.wled.me` in a new window when you click
  the locate button, to set latitude/longitude. Result comes back by `postMessage`, and
  the origin *is* checked (`:347`).

**The one thing the device does contact off-LAN by itself: NTP.** Default
`0.wled.pool.ntp.org` (`wled.h:338`), UDP 123, configurable, disableable. It is a
vendor-branded alias into the public NTP pool.

`wled.me` also appears at `wled_server.cpp:339`, but only as a *string comparison* in
the captive-portal check — no connection is made.

---

## 2. What it listens on

All of this is unauthenticated unless stated.

| Port | Proto | What | Notes |
| --- | --- | --- | --- |
| 80 | TCP | HTTP + WebSocket | the whole UI and JSON API |
| 5568 | UDP | E1.31 / sACN | `wled.h:467`, configurable |
| 6454 | UDP | Art-Net | `ESPAsyncE131.h:50` |
| 4048 | UDP | DDP | `ESPAsyncE131.h:51` |
| 21324 | UDP | WLED sync notifier | `udpPort`, also used for Hyperion/TPM2 |
| 19446 | UDP | Hyperion | `wled.h:681` |
| 2390 | UDP | NTP client socket | local port |
| 3232 | TCP | ArduinoOTA | only when `aOtaEnabled`; gated by `otaLock` + PIN (`wled.cpp:135`) |
| 5353 | UDP | mDNS | advertises `_http._tcp` and `_wled._tcp`, **with the MAC in a TXT record** (`wled.cpp:941`) |
| 1900 | UDP | SSDP (Alexa emulation) | when Alexa is enabled |
| 53 | UDP | DNS | **AP mode only**, captive portal wildcard (`wled.cpp:749`) |

Any device on the LAN that can reach port 80 can drive the lights, read the full
config, and — depending on the settings below — reflash the firmware.

---

## 3. Authentication: what is gated and what is not

The gate is `correctPIN`, and its default is the thing to understand:

```c
WLED_GLOBAL char settingsPIN[5] _INIT(WLED_PIN);          // empty unless built with one
WLED_GLOBAL bool correctPIN     _INIT(!strlen(settingsPIN));   // wled.h:570-571
```

**With no PIN set — the default — `correctPIN` is `true`.** Everything PIN-gated is
therefore open.

| Endpoint | Gate | Open by default? |
| --- | --- | --- |
| `GET /json/*` | none | yes |
| `POST /json/state` | **none at all** | yes |
| `POST /json/cfg` | `correctPIN` (`wled_server.cpp:452`) | yes |
| `/settings*` | `correctPIN` (`set.cpp:22`) | yes |
| `/edit` (filesystem browse/read/write/delete) | `correctPIN` (`:245`) | yes |
| `/upload` | `correctPIN` (`:207`) | yes |
| `/update` (firmware OTA) | subnet + `correctPIN` + `otaLock` (`:543-558`) | yes — see below |
| `/updatebootloader` | same | yes |
| `/reset` (reboot) | **none** (`:408`) | yes |

`otaLock` defaults to `false` unless the build defines `WLED_OTA_PASS` (`wled.h:559`),
which our `esp32s3_dmx` env does not. The remaining OTA protection is then the subnet
check at `wled_server.cpp:543`: with `otaSameSubnet` on (default) and no PIN set, the
client must be on the same subnet.

**Net effect on a default build: anyone on your LAN can reflash the device.** That is
the single most consequential finding here, and it is a deliberate upstream tradeoff
for ease of setup, not a bug.

**Notably well handled:** `wsec.json` — which holds the WiFi PSK, AP password, MQTT
password and OTA password — is explicitly excluded from `/edit` listing and download,
returning 403 (`wled_server.cpp:272-273`, `:304-305`).

---

## 4. CORS: the LAN boundary is thinner than it looks

```c
DefaultHeaders::Instance().addHeader(F("Access-Control-Allow-Origin"), "*");
DefaultHeaders::Instance().addHeader(F("Access-Control-Allow-Methods"), "*");
DefaultHeaders::Instance().addHeader(F("Access-Control-Allow-Headers"), "*");
```
`wled_server.cpp:352-354` — applied to **every response**.

Combined with section 3, this means **any web page you visit, in any browser on your
network, can script this device** — read its full configuration, change its state,
write its config, trigger a reboot, and read the responses. Wildcard
`Allow-Methods`/`Allow-Headers` means even preflighted JSON POSTs succeed. The attacker
needs the device's IP, which is discoverable from the browser by scanning the local
range or via mDNS.

This is the mechanism by which an internet page reaches a LAN appliance. It is not
theoretical, and it is not mitigated by "it's only on my LAN".

---

## 5. Information disclosure

`GET /json/info` is unauthenticated and includes MAC address (`json.cpp:932`), local IP
(`:939`), the BSSID of the AP you are connected to (`:822`), firmware version, chip
model, SDK version, uptime, free heap, filesystem usage, LED count and configuration,
and `deviceId`.

`GET /json/net` is worse: it triggers a **WiFi scan and returns nearby SSIDs and
BSSIDs** (`json.cpp:1077-1079`). With the CORS policy above, any page you visit can
retrieve a list of the access points around your device. BSSID lists are directly
geolocatable against public wardriving databases — this is a location disclosure
primitive, not just a network inventory.

`GET /json/cfg` returns the whole configuration. Passwords are stored in `wsec.json`
rather than `cfg.json`, and are normally replaced by length fields (`pskl`), so
credentials are not in it — but SSIDs, MQTT broker address, Hue bridge IP, and every
other setting are.

---

## 6. What leaves the LAN, summarised

| Destination | Initiated by | When | Contains |
| --- | --- | --- | --- |
| `0.wled.pool.ntp.org:123` | **device** | periodically, if NTP enabled | nothing but an NTP request |
| `usage.wled.me` | **browser** | UI load after a version change, with consent | device/config fingerprint + stable `deviceId` |
| `api.github.com`, `download.wled.me` | **browser** | opening the update page | your IP to GitHub |
| `locate.wled.me` | **browser** | clicking locate | whatever that page does with your location |
| MQTT broker | **device** | continuously, if configured | full state; **broker is user-set and may be on the internet, plaintext — `mqttServer` comment notes "no SSL"** |

---

## 7. If you want to reduce exposure

Roughly in order of value for effort:

1. **Set a settings PIN.** Closes `/settings`, `/edit`, `/upload`, `/json/cfg` and OTA
   in one move. Note it does *not* close `POST /json/state`.
2. **Build with `WLED_OTA_PASS`** so `otaLock` defaults on.
3. **Set `neverAsk`** in `/version-info.json` if you do not want the upgrade prompt or
   report at all.
4. **Disable NTP**, or point it at a local time source, if you want zero unsolicited
   outbound traffic from the device.
5. **Tighten CORS.** Serving `Access-Control-Allow-Origin: *` is what makes remote pages
   able to drive the device; the UI is served from the device itself and does not need
   it. This is a fork-local change we could make.
6. **Segregate the network.** These are appliances with no authentication by default;
   a VLAN or guest network is the honest control.

## 8. Proving it empirically

The sections above are what the source says. Confirming it on the wire is a separate
exercise, and worth doing: a code audit cannot see a compromised dependency, a library
doing its own DNS, or a build that is not the one you read.

**Watch what it actually sends.** Put the device on its own SSID/VLAN and capture at the
gateway, or mirror its switch port:

    tcpdump -i <iface> -n host <device-ip> and not net 192.168.0.0/16

The `not net` clause removes LAN chatter so anything left is WAN-bound. Expect, over a
long idle capture: DHCP, ARP, mDNS, and NTP to the pool. Nothing else, unless MQTT is
configured to an off-LAN broker. Leave it running overnight — a report that only fires
on a version change will not show up in five minutes.

The stronger version is to make it prove it under duress: block egress for that device
at the router and see whether anything breaks. Only the clock should drift.

**Watch what reaches it.** The device cannot receive unsolicited WAN traffic unless
something forwards it: a port forward, UPnP, or a cloud relay. WLED does not do UPnP or
NAT-PMP and has no outbound tunnel, so the exposure is whatever your router was told to
do. Verify from outside rather than assuming — from a phone on mobile data, or any host
off your network:

    nmap -Pn -p 80,3232,5568,6454,4048,21324,19446 <your-public-ip>

All should be filtered. Repeat after any router firmware update; UPnP defaults have a
habit of coming back.

**Confirm the binary matches the source.** Everything here describes this tree. If the
running firmware came from a release rather than your own build, the audit applies to
what you read, not necessarily to what is flashed. `/json/info` reports version and
release name, and a locally built binary you flashed yourself is the only way to close
that gap completely.

**Where the browser fits.** Remember that the usage report in section 1 leaves from
*your machine*, not the device, so a capture filtered on the device IP will never show
it. To see that one, capture on the host you browse from, or watch the Network tab with
the WLED UI open after a firmware upgrade.

## Out of scope for this pass

Usermods (only the default `audioreactive` was considered), the bundled dependencies
under `wled00/src/dependencies/`, the ESP-NOW implementation, and the ESPAsyncWebServer
library itself — a memory-safety review of the request parsers is a separate job from
this surface audit.
