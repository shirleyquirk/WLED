"""Build WLED's embedded web pages without Node or npm.

    python3 tools/webui/build.py [--force]

Makes the same wled00/html_*.h and js_*.h symbols as tools/cdata.js, and reads its list of pages as text, so a page added
there is picked up. An option it doesn't know is an error. Pages are minified by main.go, built from the git submodules
beside this file. Without Go or the submodules they are only trimmed and gzipped, which works but takes about 60 KB more flash.
"""
import gzip, json, os, re, shutil, subprocess, sys, zlib

here = os.path.dirname(os.path.abspath(__file__))
root = os.path.dirname(os.path.dirname(here))
data = os.path.join(root, "wled00/data")
cdata = open(os.path.join(root, "tools/cdata.js"), encoding="utf-8").read()
pkg = json.load(open(os.path.join(root, "package.json"), encoding="utf-8"))
repo = re.sub(r"\.git$", "", re.sub(r"^git\+", "", pkg["repository"]["url"]))

LICENSE = lambda s: re.sub(r"^/\*![\s\S]*?\*/", "", s)
PRE = {  # applied before compression, as in cdata.js
    "iro.js": LICENSE, "omggif.js": LICENSE,
    "style.css": lambda s: s.replace("%%", "%", 1),
    "usermod.htm": lambda s: re.sub(r'fetch\("http://.*/win', 'fetch("/win', s, flags=re.S),
}
POST = {  # applied to the generated C text
    "msg.htm": lambda s: re.sub(r"<h2>.*</body>", "<h2>%MSG%</body>", s, flags=re.S),
    "dmxmap.htm": lambda s: "\n#ifdef WLED_ENABLE_DMX\n" + re.sub(r"function FM\(\) ?\{", "function FM() {%DMXVARS%\n", s)
        + '\n#else\nconst char PAGE_dmxmap[] PROGMEM = R"=====()=====";\n#endif\n',
}

def adopt(s):
    for u in ("https://github.com/atuline/WLED", "https://github.com/wled-dev/WLED"):
        s = s.replace(u, repo)
    return s.replace("##VERSION##", pkg["version"])

def read(p):
    with open(p, encoding="utf-8") as f: return f.read()

def inline(path, css):
    folder = os.path.dirname(path)
    def local(u):
        if re.match(r"(https?:)?//|data:|/", u): return None
        p = os.path.realpath(os.path.join(folder, u))
        if not p.startswith(os.path.realpath(data) + os.sep): raise SystemExit(f"{path}: {u} is outside wled00/data")
        return p
    def script(m):
        p = local(m[1])
        return m[0] if not p else "<script>" + re.sub(r"</(script)", r"<\\/\1", read(p), flags=re.I) + "</script>"
    def style(m):
        p = local(m[1])
        if not p: return m[0]
        t = read(p)
        if re.search(r"url\((?!\s*['\"]?(?:data:|https?:|#))", t): raise SystemExit(f"{p}: relative url() needs handling")
        return "<style>" + t + "</style>"
    h = re.sub(r'<script src="([^"]+)"[^>]*>\s*</script>', script, read(path))
    return re.sub(r'<link rel="stylesheet" href="([^"]+)"[^>]*>', style, h) if css else h

def arr(name, b):
    if len(b) > 65535: raise SystemExit(f"{name}: {len(b)} bytes does not fit its uint16_t length")
    rows = [", ".join(f"0x{x:02x}" for x in b[i:i + 16]) for i in range(0, len(b), 16)]
    return f"const uint16_t {name}_length = {len(b)};\nconst uint8_t {name}[] PROGMEM = {{\n  " + ",\n  ".join(rows) + "\n};\n\n"

def trim(s):  # drop indentation, trailing blanks and empty lines; line breaks stay, so JavaScript parses the same
    return re.sub(r"\n+", "\n", re.sub(r"[ \t]*\r?\n[ \t]*", "\n", s)).strip()

def fresh(outputs):
    try: built = min(os.path.getmtime(os.path.join(root, o)) for o in outputs)
    except FileNotFoundError: return False
    sources = [os.path.join(root, "package.json"), os.path.join(root, "tools/cdata.js")]
    for top in (data, here):
        for d, _, names in os.walk(top): sources += [d] + [os.path.join(d, n) for n in names]
    return all(os.path.getmtime(f) <= built for f in sources if os.path.exists(f))

def build_minifier():
    go = shutil.which("go")
    missing = [d for d in ("minify", "parse") if not os.path.exists(os.path.join(here, d, "go.mod"))]
    if not go or missing:
        why = "Go is not installed" if not go else "run: git submodule update --init"
        print(f"web UI: NOT minified ({why})")
        return None
    out = os.path.join(root, "build_output", "webui.exe" if os.name == "nt" else "webui")
    # Nothing may be downloaded: only the submodules and Go's own library.
    env = dict(os.environ, GOPROXY="off", GOTOOLCHAIN="local", GOWORK="off", GOFLAGS="-mod=mod", CGO_ENABLED="0")
    if subprocess.run([go, "build", "-trimpath", "-o", out, "."], cwd=here, env=env).returncode:
        raise SystemExit("web UI: the minifier did not build (it needs Go 1.26 or newer)")
    return out

def shrink(s, kind):
    if not MINIFY: return trim(s)
    r = subprocess.run([MINIFY, kind], input=s, capture_output=True, encoding="utf-8")
    if r.returncode or not r.stdout.strip(): raise SystemExit(f"minify failed: {r.stderr[:500]}")
    return r.stdout

gz = lambda s, kind="html": gzip.compress(shrink(s, kind).encode(), 9, mtime=0)
code = re.sub(r"^\s*//.*$", "", cdata, flags=re.M)
if "--force" not in sys.argv and fresh(set(re.findall(r'"(wled00/(?:html|js)_\w+\.h)"', code))):
    print("web UI: already built")
    raise SystemExit
MINIFY = build_minifier()
total = 0
headers = {}

for src, out, page, rest in re.findall(r'^writeHtmlGzipped\("([^"]+)", "([^"]+)", \'(\w+)\'(, false)?\);', code, re.M):
    b = gz(adopt(inline(os.path.join(root, src), not rest))); total += len(b)
    headers[out] = "// Generated by tools/webui/build.py\n#define WEB_BUILD_TIME @STAMP@\n\n" + arr("PAGE_" + page, b)

groups = re.findall(r'^writeChunks\(\s*"([^"]+)",\s*\[(.*?)^  \],\s*"([^"]+)"\s*\);', code, re.M | re.S)
if len(groups) != len(re.findall(r"^writeChunks\(", code, re.M)): raise SystemExit("cdata.js layout changed: cannot read page list")
for d, body, out in groups:
    c = "// Generated by tools/webui/build.py\n"
    specs = re.split(r"^    \{", body, flags=re.M)[1:]
    for s in specs:
        g = dict(re.findall(r'^\s+(file|name|method|filter|prepend|append): "([^"]*)"', s, re.M))
        n = g["file"]; p = os.path.join(root, d, n)
        if ("mangle:" in s) != (n in PRE or n in POST): raise SystemExit(f"{n}: mangle rule differs from cdata.js")
        if g["method"] == "binary": b = open(p, "rb").read(); c += arr(g["name"], b); total += len(b)
        elif g["method"] == "gzip": b = gz(PRE.get(n, str)(adopt(read(p))), {"js": "js", "css": "css"}.get(n.rsplit(".")[-1], "html")); c += arr(g["name"], b); total += len(b)
        elif g["method"] == "plaintext":
            t = adopt(read(p)); total += len(t)
            c += POST.get(n, str)(f'const char {g["name"]}[] PROGMEM = R"{g["prepend"]}{t}{g["append"]}";\n\n')
        else: raise SystemExit(f"{n}: unknown method")
    headers[out] = c

# Browsers keep a page until this number changes. cdata.js uses the time. This is made from the pages themselves, so it
# changes when they do, and building the same source twice gives the same firmware.
stamp = zlib.crc32("".join(headers[out] for out in sorted(headers)).encode()) & 0x7FFFFFFF
for out, text in headers.items():
    with open(os.path.join(root, out), "w") as f: f.write(text.replace("@STAMP@", str(stamp), 1))
print(f"web UI: {total} bytes of flash")
