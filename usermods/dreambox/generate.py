# Makes nim/, the C++ that dreambox.cpp calls, from source/. PlatformIO runs this before it builds the usermod.
import os, re, shutil, subprocess, sys

Import("env")  # noqa: F821

WANTED = "1.6.14"
source = os.path.join(os.getcwd(), "source")          # PlatformIO starts this in the library's folder


def stop(why):
    sys.stderr.write(f"\nDreambox: {why}\nIt's written in Nim, and needs Nim {WANTED}. "
                     "On Ubuntu 24.04: sudo apt install nim. Otherwise see usermods/dreambox/readme.md\n\n")
    env.Exit(1)  # noqa: F821


nim = shutil.which("nim")
if not nim:
    stop("there's no Nim here")
found = re.search(r"Version (\S+)", subprocess.run([nim, "--version"], capture_output=True, text=True).stdout)
if not found or found[1] != WANTED:
    stop(f"this is Nim {found[1] if found else 'of some kind'}")
run = subprocess.run([nim, "--hints:off", "cpp.nims"], cwd=source, capture_output=True, text=True)
if run.returncode:
    stop("Nim couldn't make the C++:\n" + (run.stdout + run.stderr)[-3000:])
print(run.stdout.strip().splitlines()[-1])
