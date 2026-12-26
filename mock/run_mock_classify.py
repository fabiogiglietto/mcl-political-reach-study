"""Offline test of classify_political.py with stand-ins for the two models.
Usage: run_mock_classify.py <dir> <step> [quality]   (called by run_mock_content.R)
The stand-ins read the planted class from a word in the made-up text."""
import os, sys, zlib
D, STEP = sys.argv[1], sys.argv[2]; Q = float(sys.argv[3]) if len(sys.argv) > 3 else 2.2
os.environ["CONTENT_HOME"], os.environ["CONTENT_SHARED"] = D + "/home", D + "/shared"
sys.dont_write_bytecode = True; sys.path.insert(0, os.getcwd())
import numpy as np
import classify_political as c

def signal(t, salt):                             # planted class plus noise fixed by the text
    r = np.random.default_rng(zlib.crc32((salt + t).encode())); return (1 if "governo" in t else -1) * Q / 2 + r.normal()

c.zero_shot = lambda texts, h, **k: np.array([1 / (1 + np.exp(-2 * signal(t, h[:9]))) for t in texts])
def emb(texts, **k):
    e = np.array([[signal(t, "e" + str(i)) if i < 2 else signal("x" + t, str(i)) * 0 + np.random.default_rng(zlib.crc32((str(i) + t).encode())).normal() for i in range(12)] for t in texts])
    return e / np.linalg.norm(e, axis=1, keepdims=True)
c.embed = emb
if STEP == "unit":
    y = np.array([1, 1, 1, 0, 0, 1]); z = np.array([1, 1, 0, 0, 1, 1])
    assert abs(c.macro_f1(y, z) - (.75 + .5) / 2) < 1e-12
    assert abs(c.macro_f1(y, z, np.array([1, 1, 2, 1, 1, 1.])) - (6 / 9 + 2 / 5) / 2) < 1e-12
    assert abs(c.kappa([1, 1, 0, 0], [1, 0, 0, 0]) - .5) < 1e-12 and np.isnan(c.kappa([1, 1], [1, 1]))
    assert c.allocate([1, 50, 50], 21).tolist() == [1, 10, 10] and c.allocate([2, 3], 10).tolist() == [2, 3]
    r = np.random.default_rng(1); X = r.normal(size=(4000, 3)); p = 1 / (1 + np.exp(-(.5 + X @ [1, -2, 0]))); b = c.fit_lr(X, (r.random(4000) < p) * 1, l2=1e-6)
    assert abs(b - [.5, 1, -2, 0]).max() < .15
    print("PASS - F1, kappa, allocation and regression give the known values"); sys.exit()
c.STEPS[STEP]()
