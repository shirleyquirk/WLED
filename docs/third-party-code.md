# Third-party code in this fork

Decided by Benjamin, 26 Dec 2026. This is about our fork, not upstream WLED.

## The plan

1. **No npm**, or anything like it (npx, yarn, pnpm), in builds, tests or workflows. `dreambox.yml` fails if it comes back.
2. **Look before running.** New third-party code gets a security check before it's run, and what was found is written
   down here: who makes it, what else it pulls in, what runs when it's installed, what it can reach, known holes.
3. **Pin it.** To a commit or a hash, not a branch, `latest` or a range.
4. **Rather own it.** If what we need is small, write it, or take the source in as a submodule we can read.

## What replaced npm

WLED turns its web pages into C headers with a Node script, which needs 69 npm packages. Its `build_ui.py` ran
`npm ci` on every firmware build. Now:

- `tools/webui/build.py` (Python's own library, nothing else) does the same job. It reads the list of pages out of
  `tools/cdata.js`, so a page that upstream adds is picked up.
- `tools/webui/main.go` does the minifying, with [tdewolff/minify](https://github.com/tdewolff/minify) and its parser,
  both MIT, by the same author. They're git submodules, pinned to release 2.25.0. Nothing is downloaded while building.
- The Dreambox page is squashed with the same thing, instead of terser.

What was checked on 26 Dec 2026: apart from each other the two use only Go's own library, with no C or assembly, and
nothing in the parts we use opens a connection or starts a program. The npm list is in upstream's `package-lock.json`.

`package.json`, `package-lock.json`, `tools/cdata.js` and its test stay, so that merging from upstream stays easy.
`build.py` reads two of them. Nothing runs them. Upstream's test of `cdata.js` is gone from the workflows.

**When merging from upstream**, keep our side of `pio-scripts/build_ui.py`, of the workflows and of the pinned libraries.
**To update minify**, read the changes between the two tags, move both submodules to the same release, update `go.mod`,
and open WLED's pages in a browser.

## Nim

The Dreambox effect's engine is written in Nim. `usermods/dreambox/dreambox.nimble` says which versions will do. CI uses
the latest from nim-lang.org. The engine needs no packages today. Nimble's are welcome, like Python's: look at who
makes one and what it does first, as with anything else here.

## What's pinned

Pinned on 26 Dec 2026, to what was in use that day. `dreambox.yml` fails if an action or a library in `platformio.ini`
comes loose.

- **Libraries:** `QuickESPNow` was a branch, `ESPAsyncWebServer` a tag and `AnimatedGIF` a range. To update one, read
  its changes first.
- **`esp-mdns-fix`** came with WLED 16.1.0, pinned by WLED. It replaces the framework's own mDNS code, where ordinary
  network traffic could crash the controller. It's Espressif's source plus fixes, each in a commit of its own, by a WLED
  maintainer. No compiled files in it, and no scripts.
- **Workflow actions:** all GitHub's own, by commit, with the version beside it.
- **The page tests' Python packages:** versions and hashes, in `usermods/dreambox/test/page/requirements*.txt`. None had
  a known hole that day. Selenium was pinned but not run. Playwright brings its own Node, and downloads its browsers
  without a hash of ours. It only runs tests, never a build.

## Which workflows run here

| Workflow | Here |
| --- | --- |
| `dreambox.yml`, `dreambox-page.yml` | Ours. On pushes and pull requests to `dreambox-16`, and `dreambox.yml` on `wled-effect-*` too |
| `wled-ci.yml`, with `build.yml` | Kept, for work going upstream: all 23 boards, on branches called `upstream-*` and pull requests to `main` |
| `usermods.yml` | Removed. It skips pull requests from the same repo, so it never did anything here |
| `nightly.yml`, `release.yml` | Removed. They publish WLED's own releases, with other people's actions holding a GitHub token |
| `pr-merge.yaml`, `test.yaml` | Removed. They tell WLED's Discord and web installer, and need WLED's secrets |
| `stale.yml` | Removed. It closes old issues and pull requests |

**Each branch has its own copies, and timed workflows run from `main`,** which mirrors upstream. Removing `nightly.yml`
here doesn't stop the one on `main`: that has to be disabled on GitHub's Actions page, and `stale.yml` too if it shows up there.

## Still to do

Known, not fixed yet, most worth doing first:

- [ ] PlatformIO downloads the compiler and the ESP32 framework without a checksum of ours to compare them with.
- [ ] WLED's file editor, `/edit`, loads its editor from cdnjs.cloudflare.com with no integrity check. That script runs
      with full access to the controller.
