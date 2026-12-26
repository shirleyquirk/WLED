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

**When merging from upstream**, keep our side of `pio-scripts/build_ui.py` and of the workflows' npm steps.
**To update minify**, read the changes between the two tags, move both submodules to the same release, update `go.mod`,
and open WLED's pages in a browser.

## Still to do

Known, not fixed yet, most worth doing first:

- [ ] `QuickESPNow` is built from a *branch* in `platformio.ini`, so its author can change our firmware. On 26 Dec 2026
      the branch was at `2985a4a6eb67b9f3bc07e7b6b267716ac1b0c4b9`. `AnimatedGIF` has a range, `^1.4.7`. Pin both.
- [ ] Our workflows use GitHub's own actions by tag (`@v4`), which can be moved. Pin them to commits.
- [ ] `pip install playwright` in `dreambox-page.yml` has no version, and Playwright brings its own Node with it.
- [ ] Upstream's `nightly.yml`, `release.yml`, `pr-merge.yaml`, `stale.yml` and `test.yaml` do nothing for us, and hand
      GitHub tokens to other people's actions, mostly by tag. Switch them off in this fork.
- [ ] PlatformIO downloads the compiler and the ESP32 framework without a checksum of ours to compare them with.
- [ ] WLED's file editor, `/edit`, loads its editor from cdnjs.cloudflare.com with no integrity check. That script runs
      with full access to the controller.
