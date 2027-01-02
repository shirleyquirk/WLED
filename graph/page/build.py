"""Builds the patch editor: build/index.html, one file that needs nothing else. Run get-microhs.sh first.
Needs nim 2, clang with wasm-ld, and Python with Pillow."""
import base64, json, os, re, shutil, subprocess
from pathlib import Path

here = Path(__file__).resolve().parent
graph, out, mhs = here.parent, here / "build", here / "microhs"
EXAMPLES = ["spots", "ball", "oneDot", "sway", "twoDots", "manyDots", "spin", "ring", "blurred", "comet", "hill", "snake", "sweep", "runner", "rings", "glass", "holes", "flowers"]


def run(*command, cwd=here, **env):
    subprocess.run([str(c) for c in command], cwd=cwd, check=True, env={**os.environ, **env})


def compiler_package():
    """The language, compiled, so that an edit only has to compile the patch."""
    code = out / "language"
    shutil.copytree(here / "lib", code, dirs_exist_ok=True)
    for name in ["Graph", "Region", "Patch", "Format"]:
        text = (graph / f"{name}.hs").read_text()
        # MicroHs gives getField the field's name as well.
        (code / f"{name}.hs").write_text(re.sub(r"where getField ", "where getField _ ", text))
    mhs_run = [mhs / "bin/mhs", "-i", "-i.", f"-a{mhs / 'base'}"]
    run(*mhs_run, "-Planguage-1", "-olanguage-1.pkg", "Graph", "Region", "Patch", "Format", cwd=code, MHSDIR=str(mhs))
    run(mhs / "bin/mhs", "-Q", "language-1.pkg", out / "package", cwd=code, MHSDIR=str(mhs))
    return {str(p.relative_to(out / "package")): p for p in (out / "package").rglob("*") if p.is_file()}


def player():
    lib = subprocess.run(["nim", "--hints:off", "--verbosity:0", "--eval:import std/os; echo getCurrentCompilerExe().parentDir.parentDir / \"lib\""],
                         capture_output=True, text=True, check=True).stdout.strip()
    run("nim", "c", "--hints:off", "--compileOnly", "--noMain:on", "--cpu:wasm32", "--os:any", "--mm:arc", "--panics:on",
        "-d:release", "-d:useMalloc", "-d:noSignalHandler", f"--nimcache:{out / 'wasm'}", "wasm.nim")
    shown = re.findall(r"^proc (\w+).*\{\.exportc\.\}", (here / "wasm.nim").read_text(), re.M)
    run("clang", "--target=wasm32", "-mbulk-memory", "-O3", "-w", "-nostdlib", f"-I{lib}", "-isystem", "libc", "-Wl,--no-entry",
        "-Wl,-z,stack-size=65536", *(f"-Wl,--export={name}" for name in ["NimMain", *shown]), "-o", out / "player.wasm",
        *sorted((out / "wasm").glob("*.c")), "libc/libc.c")
    return out / "player.wasm"


def examples():
    """The guide's patches as text, each with the definitions of ours that it uses."""
    pieces = {}
    for file in ["Patches.hs", "Guide.hs"]:
        for piece in re.split(r"\n\n(?=\S)", (graph / file).read_text()):
            if named := re.search(r"^(\w+) ::", piece, re.M):
                pieces[named[1]] = piece.strip()
    def text(name):
        helpers = [h for h in ["sunset", "average", "arch"] if re.search(rf"\b{h}\b", pieces[name])]
        return "\n\n".join(pieces[n] for n in [name, *helpers]) + "\n"
    return {name: text(name) for name in EXAMPLES}


def lights():
    """Where each light is from above, as patches see it, and how high."""
    layout = json.loads((graph / "../usermods/dreambox/source/trees/first/tree-layout.json").read_text())
    run("make", "-s", "build/lights.txt", cwd=graph)
    above = [[float(n) for n in line.split()] for line in (graph / "build/lights.txt").read_text().splitlines()]
    high = [round(l["y"] / layout["high"], 4) for l in layout["lights"] if l["on"]]
    assert len(above) == len(high)
    return [[*place, y] for place, y in zip(above, high)]


def main():
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir()
    b64 = lambda path: base64.b64encode(path.read_bytes()).decode()
    data = {
        "examples": examples(), "lights": lights(), "main": (here / "Main.hs").read_text(),
        "package": {name: b64(path) for name, path in compiler_package().items()},
        "player": b64(player()), "compiler": b64(mhs / "web-mhs/mhs-embed.wasm"),
        "worker": (here / "worker.js").read_text() + (mhs / "web-mhs/mhs-embed.js").read_text(),
    }
    page = (here / "index.html").read_text()
    # A script of JSON ends at the first "</", so there mustn't be one.
    page = page.replace("/*DATA*/", json.dumps(data).replace("</", "<\\/").replace("<!--", "<\\!--"))
    (out / "index.html").write_text(page)
    print(f"build/index.html, {len(page) / 1e6:.1f} MB")


main()
