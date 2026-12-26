Import("env")
import os
import subprocess
import sys

# Build the web pages. No Node or npm: see tools/webui/build.py
script = os.path.join(env["PROJECT_DIR"], "tools", "webui", "build.py")
if subprocess.run([sys.executable, script]).returncode:
    print('\x1b[0;31;43m' + 'The web pages did not build, see above' + '\x1b[0m')
    env.Exit(1)
