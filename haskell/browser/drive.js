const { chromium } = require('/opt/node22/lib/node_modules/playwright'); const fs = require('fs'), http = require('http'), path = require('path');
const site = __dirname + '/site', types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript' };
const s = http.createServer((q, r) => { const f = path.join(site, q.url === '/' ? 'index.html' : decodeURIComponent(q.url)); if (!f.startsWith(site) || !fs.existsSync(f)) { r.writeHead(404); return r.end(); } r.writeHead(200, { 'content-type': types[path.extname(f)] ?? 'application/octet-stream' }); fs.createReadStream(f).pipe(r); });
s.listen(8099, '127.0.0.1', async () => {
  const b = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--proxy-server=127.0.0.1:1', '--proxy-bypass-list=127.0.0.1'] });
  const p = await b.newPage(); p.on('console', m => console.log(m.text().slice(0, 600))); p.on('pageerror', e => console.log('PAGE', String(e).slice(0, 400)));
  try { await p.goto('http://127.0.0.1:8099/'); await p.waitForFunction('window.ready', null, { timeout: 80000 });
    for (const f of process.argv.slice(2)) { const [args, file] = f.split('@'); console.log('== ' + f); await p.evaluate(([a, t]) => window.go(a, t), [args, fs.readFileSync(file, 'utf8')]); }
  } catch (e) { console.log('FAIL', String(e).slice(0, 300)); } finally { await b.close(); s.close(); }
});
