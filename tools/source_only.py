#!/usr/bin/env python3
"""Fails if build output is committed: programs, archives, generated code, or a binary of a kind that isn't listed here.

    python3 tools/source_only.py

Commit what makes it instead. CI builds it, and releases go on GitHub Releases. See "Working rules" in AGENTS.md.
"""
import fnmatch, os, subprocess, sys

# Build output that's kept anyway. Say why, and what makes it.
EXCEPTIONS = {
    "usermods/dreambox/test/*.drm.gz": "dreams made with the Dreambox page, the input for the tests",
    "usermods/dreambox/test/*.gif.gz": "their clips",
}
# Always build output.
BUILT = [
    "*.bin", "*.uf2", "*.elf", "*.hex", "*.map", "*.o", "*.a", "*.so", "*.dylib", "*.dll", "*.exe",
    "*.pyc", "*.class", "*.jar", "*.whl", "*.zip", "*.gz", "*.tar", "*.xz", "*.7z",
    "wled00/html_*.h", "wled00/js_*.h", "usermods/dreambox/nim/*", "usermods/dreambox/source/index.html",
]
# Binaries that people make: pictures, fonts, films, tables, shapes.
MADE_BY_HAND = ["png", "jpg", "jpeg", "gif", "ico", "webp", "pdf", "ttf", "woff", "woff2", "wbf", "mp4", "xlsx", "stl"]
EMPTY = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"        # git's name for a folder with nothing in it


def git(*what):
    """Its output. If it fails, its own message shows and this stops."""
    return subprocess.run(["git", *what], stdout=subprocess.PIPE, text=True, check=True).stdout


os.chdir(git("rev-parse", "--show-toplevel").strip())
like = lambda name, patterns: any(fnmatch.fnmatch(name, p) for p in patterns)
names = [n for n in git("ls-files", "-z").split("\0") if n]
binary = {line.split("\t", 2)[2] for line in git("diff", "--cached", "--numstat", "-z", EMPTY).split("\0") if line.startswith("-\t-\t")}
bad = []
for name in names:
    if like(name, EXCEPTIONS):
        continue
    if like(name, BUILT):
        bad.append(f"{name}: build output")
    elif name in binary and name.rsplit(".", 1)[-1].lower() not in MADE_BY_HAND:
        bad.append(f"{name}: a binary of an unknown kind")
bad += [f"{p}: listed as an exception, but there's no such file" for p in EXCEPTIONS if not fnmatch.filter(names, p)]
print("\n".join(bad) or f"Only source: {len(names)} files, {len(EXCEPTIONS)} exceptions")
sys.exit(bool(bad))
