// Compiles one patch with MicroHs, whose own script build.py puts after this. A fresh worker for each: it's the only way
// to stop one, and MicroHs runs once.
const said = [], line = [];
let over = false, files;
const job = new Promise(done => { onmessage = e => done(e.data); });
function finish(extra) {
  if (over) return;
  over = true;
  let patch = null;
  try { patch = Module.FS.readFile('/w/out.patch'); } catch (e) { }
  if (line.length) hear(10);
  postMessage({ patch, said: said.join('\n') + (extra ? '\n' + extra : '') });
}
function hear(byte) {
  if (byte === null) return;
  if (byte !== 10) { line.push(byte); return; }
  said.push(new TextDecoder().decode(new Uint8Array(line.splice(0))));
  if (said[said.length - 1] === 'made out.patch') finish();
}
var Module = {
  arguments: ['-apackage', '-r', 'Main'],
  onAbort: what => finish('error: the compiler stopped: ' + what),
  instantiateWasm: (imports, done) => {            // everything else waits for this
    job.then(what => { files = what.files; return WebAssembly.instantiate(what.compiler, imports); }).then(done);
    return {};
  },
  preRun: [() => {
    // MicroHs's own way out. It's also called with 0 when `main` goes off to wait, so only a failure ends things here.
    quit_ = (status, why) => { if (status) finish(); throw why; };
    const FS = Module.FS;
    FS.init(() => null, hear, hear);
    for (const [name, what] of Object.entries(files)) {
      FS.mkdirTree('/w/' + name.replace(/[^/]*$/, ''));
      FS.writeFile('/w/' + name, what);
    }
    FS.chdir('/w');
  }],
};
addEventListener('unhandledrejection', e => { e.preventDefault(); finish(e.reason?.name === 'ExitStatus' ? '' : 'error: ' + e.reason); });
addEventListener('error', e => { e.preventDefault(); finish(); });
