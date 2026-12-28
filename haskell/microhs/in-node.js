// The page's own MicroHs (wasm), run in node: compile the effects and run them.
globalThis.require = require; const fs = require('fs'), path = require('path');
const [, , embed, src, ...args] = process.argv;
let out = [], t0 = performance.now(), dir = path.dirname(embed);
const put = c => { if (c !== null) { out.push(c); if (c === 10) { process.stdout.write(((performance.now() - t0) / 1000).toFixed(2) + 's ' + Buffer.from(out).toString()); out = []; } } };
globalThis.Module = { arguments: args, locateFile: f => path.join(dir, f),
  preRun: [() => { const FS = Module.FS; FS.init(() => null, put, put); FS.mkdirTree('/w'); FS.chdir('/w');
    for (const f of fs.readdirSync(src)) if (f.endsWith('.hs') || f === '.mhscache') FS.writeFile('/w/' + f, fs.readFileSync(path.join(src, f))); }],
};
process.on('exit', () => { console.log('end', ((performance.now() - t0) / 1000).toFixed(2) + 's');
  for (const f of ['programs.h', '.mhscache']) try { fs.writeFileSync(f, Module.FS.readFile('/w/' + f)); } catch (e) { console.log('no', f); } });
(0, eval)(fs.readFileSync(embed, 'utf8').replace(/^/, 'var __filename=' + JSON.stringify(embed) + ',__dirname=' + JSON.stringify(dir) + ';'));
