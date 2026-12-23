"""How well does the survey do on pretend trees?

  nim c -d:release recover.nim && python3 trees/simulate/score.py [HOW_MANY]
"""
import os, subprocess, sys, tempfile
import numpy as np

here = os.path.dirname(os.path.abspath(__file__))
recover = os.path.join(here, "..", "..", "recover")
rows = []
with tempfile.TemporaryDirectory() as tmp:
    for seed in range(100, 100 + int(sys.argv[1] if len(sys.argv) > 1 else 30)):
        out = os.path.join(tmp, str(seed))
        subprocess.run([sys.executable, os.path.join(here, "tree.py"), str(seed), out, "0", "dots"],
                       check=True, stdout=subprocess.DEVNULL)
        subprocess.run([recover, "--to:" + tmp, out + "_0.dots"], check=True, stdout=subprocess.DEVNULL)
        got = np.array(open(os.path.join(tmp, "tree-map.txt")).read().split(",")[1:], int).reshape(900, 4)
        true = np.load(out + ".npz")
        on, (x, y, z) = true["on"], true["pos"].T
        both = on & (got[:, 0] == 1)
        off = np.abs((got[:, 1] / 1e4 - np.arctan2(x, z) / (2 * np.pi) + .5) % 1 - .5) * 360
        rows.append((np.median(off[both]), max(np.median(off[k:k + 300][both[k:k + 300]]) for k in (0, 300, 600)),
                     (on & ~both).sum(), (~on & (got[:, 0] == 0)).sum() / (~on).sum()))
rows = np.array(rows)
print(f"{len(rows)} trees. Typical light: {np.median(rows[:, 0]):.1f} degrees out. "
      f"Strings lost: {(rows[:, 1] > 20).sum()}. Wrongly dark: {rows[:, 2].mean():.0f} lights a tree. "
      f"Loose ends caught: {rows[:, 3].mean() * 100:.0f}%.")
