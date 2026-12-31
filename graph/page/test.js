// Opens the built page in Chromium: the player's colours, an edit, each kind of mistake, a knob. node page/test.js [folder
// for pictures], with Playwright where node finds it.
const { chromium } = require('playwright'), fs = require('fs'), path = require('path'), assert = require('assert');
const build = path.join(__dirname, 'build'), pictures = process.argv[2];

(async () => {
  // The player, as the page has it, against the reference.
  const { lights } = JSON.parse(fs.readFileSync(path.join(build, 'index.html'), 'utf8').match(/<script type="application\/json" id="data">(.*?)<\/script>/s)[1]);
  const made = await WebAssembly.compile(fs.readFileSync(path.join(build, 'player.wasm')));
  for (const name of ['spots', 'ball', 'comet', 'flowers', 'blurred']) {
    const p = (await WebAssembly.instantiate(made, {})).exports;
    p.NimMain();
    new Float32Array(p.memory.buffer, p.inputAt(), 2 * lights.length).set([...lights.map(l => l[0]), ...lights.map(l => l[1])]);
    p.setPlaces(lights.length);
    const patch = fs.readFileSync(path.join(__dirname, `../build/${name}.patch`)), right = fs.readFileSync(path.join(__dirname, `../build/${name}.colours`));
    new Uint8Array(p.memory.buffer).set(patch, p.inputAt());
    assert(p.loadPatch(patch.length, 1e6), name);
    let furthest = 0;
    for (let t = 0; t < 10; t++) {
      const c = new Float32Array(p.memory.buffer, p.showFrame(3000 + 40 * t), 4 * lights.length);
      c.forEach((v, i) => { furthest = Math.max(furthest, 255 * Math.abs(v - right.readFloatLE(4 * (t * c.length + i)))); });
    }
    console.log(name, 'furthest off, of 255:', furthest.toFixed(4));
    assert(furthest < 0.5, name);
  }

  const browser = await chromium.launch({ args: ['--proxy-server=127.0.0.1:1'] });
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2, hasTouch: true, isMobile: true });
  const wrong = [];
  page.on('pageerror', e => wrong.push(String(e)));
  const said = () => page.locator('#say').textContent();
  const until = re => page.waitForFunction(([s, f]) => new RegExp(s, f).test(document.getElementById('say').textContent), [re.source, re.flags], { timeout: 40000 });
  await page.goto('file://' + path.join(build, 'index.html'));
  await until(/^Playing spots/);
  console.log(await said());
  if (pictures) await page.screenshot({ path: path.join(pictures, 'phone.png') });

  const lit = () => page.evaluate(() => { const c = document.getElementById('tree'), d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data; let s = 0; for (let i = 0; i < d.length; i += 4) s += d[i] + d[i + 1] + d[i + 2]; return s; });
  const before = await lit();
  await page.locator('#knob-0').evaluate(s => { s.value = 0.3; s.dispatchEvent(new Event('input')); });
  await page.waitForTimeout(200);
  const after = await lit();
  assert(after > before * 1.1, 'a wider spread lights more: ' + before + ' to ' + after);

  const start = 'mine :: Patch Lights\nmine = do\n';
  const cases = [
    ['  dot <- circle { size = 0.5 }\n  look lights dot\n', /Line 4: .*lights/],
    ['  dot <- circle { size = 0.5 }\n  lights <- place\n  look dot lights\n', /Line 5: type mismatch/],
    ['  dot <- circle { sise = 0.5 }\n  lights <- place\n  look lights dot\n', /Line 3: “sise” isn't an input/],
    ['  dot <- circle { levels = 5 }\n  lights <- place\n  look lights dot\n', /Line 3: “levels” isn't an input/],
    ['  dot <- circle { size = 0.5\n  lights <- place\n  look lights dot\n', /Line 4: This doesn't read/],
    ['  dot <- diffuse { levels = 5 }\n  lights <- place\n  look lights dot\n', /diffuse needs a grid/],
    ['  a <- cells 6 6\n  b <- cells 8 8\n  c <- lighten a b\n  lights <- place\n  look lights c\n', /refused.*different sizes/],
    ['  dot <- circle { size = wide }\n  lights <- place\n  look lights dot\n  where wide = knob “wide” 0.5 (0.1, 1)\n', /^Playing mine/],
  ];
  for (const [body, re] of cases) {
    await page.locator('#text').fill(start + body);
    try { await until(re); } catch { throw new Error('expected ' + re + ', and it says: ' + await said()); }
    console.log(JSON.stringify(await said()));
    if (pictures && /type mismatch/.test(re.source)) await page.screenshot({ path: path.join(pictures, 'mistake.png') });
  }
  assert.equal(await page.locator('#knobs label').textContent(), 'wide0.50');

  // Every example, and what's typed is still there after a reload.
  await page.reload();
  await until(/^Playing mine/);
  for (const name of await page.locator('#which option').allTextContents()) {
    await page.locator('#which').selectOption(name);
    if (name === 'spots') await page.locator('#again').click();
    await until(new RegExp('^Playing ' + name + '\\b'));
    console.log(await said());
  }
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), 390);
  if (pictures) {
    await page.locator('#side').click();
    await page.setViewportSize({ width: 1280, height: 800 });
    await page.waitForTimeout(500);
    await page.screenshot({ path: path.join(pictures, 'wide.png') });
  }
  assert.deepEqual(wrong, []);
  await browser.close();
  console.log('the page works');
})().catch(e => { console.error(e.message); process.exit(1); });
