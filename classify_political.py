"""Causal test B, step 2: is a politician's post political? (plan_it_v3.md)

Runs in the SRE, Python 3 kernel, on a GPU server. Makes no MCL calls. Prints
counts, scores and times only, never a post. Post text stays in the SRE.

Political = laws, elections or social topics (Meta's wording).

Before anything else, YOU download the two approved models in a notebook cell and
type `agree` at each prompt. This is your agreement with Meta: do not script it.

    from fbri.package_managers.huggingface import hf_download_repo
    hf_download_repo("MoritzLaurer/mDeBERTa-v3-base-xnli-multilingual-nli-2mil7")
    hf_download_repo("sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2")

Then, one step at a time:  %run classify_political.py <step>

    check     files, GPU and a trial on made-up sentences
    draw      score pool.csv and draw the 600 posts to hand-code
    agree     agreement of the two coders, and the posts they must settle together
    develop   choose classifier and threshold on the development half
    test      the one and only run on the test half, and the go / no-go rule
    time      speed on 1,000 posts of texts.csv
    classify  classify texts.csv (can be stopped and started again)

Three candidates, fixed before any post was coded: the zero-shot model with an
English and with an Italian hypothesis, and a logistic regression on frozen
sentence embeddings. The models are used unmodified: nothing is fine-tuned.
Score = macro F1 (mean of the F1 of the two classes), with weights that undo the
sampling by score, so that every group and year counts the same.
"""
import json, os, sys, time
import numpy as np
import pandas as pd

HOME = os.environ.get("CONTENT_HOME", os.path.expanduser("~/itapol/v3/content"))
SHARED = os.environ.get("CONTENT_SHARED", os.path.expanduser("~/shared/itapol/r39_comparison/v3/content"))
HF = os.path.expanduser("~/huggingface")
NLI_DIR = f"{HF}/MoritzLaurer/mDeBERTa-v3-base-xnli-multilingual-nli-2mil7/main"
EMB_DIR = f"{HF}/sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2/main"
HYP = {"nli_en": "This text is about politics, laws, elections or social issues.",
       "nli_it": "Questo testo parla di politica, leggi, elezioni o temi sociali."}
CANDIDATES = ["nli_en", "nli_it", "emb_lr"]
N_BOTH, N_ALONE = 150, 225                       # 600 posts, 375 for each coder
BINS = [0, .25, .75, 1.0001]
MIN_KAPPA, MIN_F1, MIN_NONPOL = .70, .80, .10    # plan_it_v3.md
CHUNK = 20000


# --- Models ---------------------------------------------------------------------
_cache = {}

def _load(path, kind):
    if path not in _cache:
        os.environ["HF_HUB_OFFLINE"] = "1"
        import torch
        from transformers import AutoModel, AutoModelForSequenceClassification, AutoTokenizer
        if not os.path.isdir(path):
            sys.exit(f"Model not found in {path}: download it first (see the top of this file)")
        cls = AutoModelForSequenceClassification if kind == "nli" else AutoModel
        dev = "cuda" if torch.cuda.is_available() else "cpu"
        # full precision: mDeBERTa is not reliable in half precision
        m = cls.from_pretrained(path, local_files_only=True).float().to(dev).eval()
        _cache[path] = (AutoTokenizer.from_pretrained(path, local_files_only=True), m, dev)
    return _cache[path]


def _batches(texts, size):                       # similar lengths together: less padding
    order = np.argsort([len(t) for t in texts], kind="stable")[::-1]
    for i in range(0, len(order), size):
        yield order[i:i + size]


def zero_shot(texts, hypothesis, batch=64, max_length=256):
    """P(entailment) against contradiction, for one hypothesis."""
    import torch
    tok, m, dev = _load(NLI_DIR, "nli")
    lab = {k.lower(): v for k, v in m.config.label2id.items()}
    keep = [lab["entailment"], lab["contradiction"]]
    out = np.full(len(texts), np.nan)
    with torch.inference_mode():
        for ix in _batches(texts, batch):
            x = tok([texts[i] for i in ix], [hypothesis] * len(ix), truncation="only_first",
                    max_length=max_length, padding=True, return_tensors="pt").to(dev)
            out[ix] = torch.softmax(m(**x).logits[:, keep].float(), -1)[:, 0].cpu().numpy()
    if not np.isfinite(out).all():
        raise RuntimeError("the model returned missing scores")
    return out


def embed(texts, batch=256, max_length=128):
    """Mean-pooled, normalised sentence embeddings."""
    import torch
    tok, m, dev = _load(EMB_DIR, "emb")
    out = None
    with torch.inference_mode():
        for ix in _batches(texts, batch):
            x = tok([texts[i] for i in ix], truncation=True, max_length=max_length, padding=True, return_tensors="pt").to(dev)
            h = m(**x).last_hidden_state; a = x["attention_mask"].unsqueeze(-1).float()
            v = torch.nn.functional.normalize((h * a).sum(1) / a.sum(1), dim=1).float().cpu().numpy()
            if out is None:
                out = np.zeros((len(texts), v.shape[1]))
            out[ix] = v
    if not np.isfinite(out).all():
        raise RuntimeError("the model returned missing embeddings")
    return out


# --- Statistics -----------------------------------------------------------------
def fit_lr(X, y, l2=1.0, steps=50):              # logistic regression, L2, intercept not penalised
    A = np.c_[np.ones(len(X)), X]; b = np.zeros(A.shape[1]); R = l2 * np.eye(A.shape[1]); R[0, 0] = 0
    for _ in range(steps):
        p = 1 / (1 + np.exp(-A @ b))
        d = np.linalg.solve((A * (p * (1 - p))[:, None]).T @ A + R + 1e-9 * np.eye(len(b)), A.T @ (y - p) - R @ b)
        b += d
        if np.abs(d).max() < 1e-8:
            break
    return b


def lr_score(X, b):
    return 1 / (1 + np.exp(-(b[0] + X @ np.asarray(b[1:]))))


def macro_f1(y, z, w=None):
    w = np.ones(len(y)) if w is None else w; f = []
    for c in (1, 0):
        tp = w[(y == c) & (z == c)].sum(); err = w[y != z].sum()
        f.append(2 * tp / (2 * tp + err) if tp + err > 0 else 0.0)
    return float(np.mean(f))


def kappa(a, b):
    a, b = np.asarray(a), np.asarray(b); po = (a == b).mean()
    pe = sum((a == c).mean() * (b == c).mean() for c in np.union1d(a, b))
    return float("nan") if pe == 1 else float((po - pe) / (1 - pe))


def best_threshold(s, y, w):
    u = np.unique(s); cand = np.r_[(u[1:] + u[:-1]) / 2, .5]
    f = np.array([macro_f1(y, (s >= t).astype(int), w) for t in cand])
    top = cand[f >= f.max() - 1e-12]
    return float(top[np.argmin(abs(top - np.median(top)))])


def folds(y, k=5, seed=1):                       # balanced by class
    f = np.zeros(len(y), int); r = np.random.default_rng(seed)
    for c in (0, 1):
        i = r.permutation(np.flatnonzero(y == c)); f[i] = np.arange(len(i)) % k
    return f


def oof_lr(X, y, seed):
    s = np.zeros(len(y)); f = folds(y, seed=seed)
    for j in range(5):
        s[f == j] = lr_score(X[f == j], fit_lr(X[f != j], y[f != j]))
    return s


def fit_candidate(name, S, y, w, seed=2):        # S: scores (zero-shot) or embeddings
    if name == "emb_lr":
        return {"coef": fit_lr(S, y).tolist(), "threshold": best_threshold(oof_lr(S, y, seed), y, w)}
    return {"threshold": best_threshold(S, y, w)}


def raw_scores(name, texts):
    return embed(texts) if name == "emb_lr" else zero_shot(texts, HYP[name])


def to_score(name, S, model):
    return lr_score(S, model["coef"]) if name == "emb_lr" else S


# --- Files ----------------------------------------------------------------------
def _p(d, f):
    return os.path.join(d, f)


def read(path):
    if not os.path.exists(path):
        sys.exit(f"{path} is missing: run the earlier step first")
    return pd.read_csv(path, dtype=str, keep_default_na=False)


def write_new(obj, path):
    if os.path.exists(path):
        sys.exit(f"{path} exists already and is not overwritten")
    os.makedirs(os.path.dirname(path), exist_ok=True); tmp = path + ".tmp"
    if isinstance(obj, pd.DataFrame):
        obj.to_csv(tmp, index=False)
    else:
        with open(tmp, "w") as h:
            json.dump(obj, h, indent=1)
    os.replace(tmp, path)


def codes(coder):
    d = read(_p(SHARED, f"gold_coder{coder}.csv"))
    if not d["code"].isin(["political", "not"]).all():
        sys.exit("a code is neither political nor not")
    return d.set_index("id")["code"]


def gold(settled=True):
    g = read(_p(SHARED, "gold.csv")); g["weight"] = g["weight"].astype(float)
    c1, c2 = g["id"].map(codes(1)), g["id"].map(codes(2))
    need1, need2 = g["who"].isin(["both", "1"]), g["who"].isin(["both", "2"])
    miss = int((need1 & c1.isna()).sum()), int((need2 & c2.isna()).sum())
    if sum(miss):
        sys.exit(f"coding is not finished: coder 1 has {miss[0]} posts left, coder 2 has {miss[1]}")
    g["c1"], g["c2"] = c1.where(need1), c2.where(need2)
    g["code"] = g["c1"].fillna(g["c2"])
    dis = (g["who"] == "both") & (g["c1"] != g["c2"])
    if settled and dis.any():
        f = _p(SHARED, "gold_coder3.csv"); s = codes(3) if os.path.exists(f) else pd.Series(dtype=str)
        g.loc[dis, "code"] = g.loc[dis, "id"].map(s)
        if g["code"].isna().any():
            sys.exit(f"{int(g['code'].isna().sum())} posts coded differently are still to be settled: gold_tool(dir, 3)")
    g["y"] = (g["code"] == "political").astype(int)
    return g, dis


# --- Steps ----------------------------------------------------------------------
def step_check():
    import torch, transformers
    print("torch", torch.__version__, "| transformers", transformers.__version__, "| GPU:",
          torch.cuda.get_device_name(0) if torch.cuda.is_available() else "NONE - start a GPU server")
    pol = ["Oggi in Parlamento abbiamo votato contro la legge di bilancio del governo.",
           "Domenica si vota: vai alle urne e scegli il futuro della tua regione.",
           "Servono subito più fondi per la sanità pubblica e per il salario minimo."]
    non = ["Buon compleanno alla mia nipotina, oggi compie cinque anni!",
           "Che bella partita ieri sera, tre gol e una grande festa allo stadio.",
           "La ricetta della domenica: lasagne al forno come le faceva la nonna."]
    ok = True
    for k, h in HYP.items():
        s = zero_shot(pol + non, h); good = s[:3].min() > s[3:].max(); ok &= good
        print(f"{k}: made-up political {np.round(s[:3], 2)}, not political {np.round(s[3:], 2)} ->", "separated" if good else "NOT separated")
    e = embed(pol + non); print("embeddings:", e.shape); assert np.allclose((e ** 2).sum(1), 1, atol=1e-4)
    print("CHECK PASSED" if ok else "CHECK FAILED: do not go on")


def allocate(sizes, total):                      # as equal as the cells allow
    n = np.zeros(len(sizes), int); sizes = np.asarray(sizes)
    while n.sum() < min(total, sizes.sum()):
        open_ = np.flatnonzero(n < sizes); left = total - n.sum(); add = max(left // len(open_), 1)
        for i in open_[np.argsort(n[open_], kind="stable")]:
            a = min(add, sizes[i] - n[i], total - n.sum()); n[i] += a
    return n


def step_draw():
    if os.path.exists(_p(SHARED, "gold.csv")):
        sys.exit("gold.csv exists already: the 600 posts are drawn once")
    p = read(_p(HOME, "pool.csv")); p["score"] = zero_shot(p["text"].tolist(), HYP["nli_en"])
    p["bin"] = np.digitize(p["score"], BINS[1:-1])
    r = np.random.default_rng(20261223); p = p.iloc[r.permutation(len(p))]
    cells = [d for _, d in p.groupby(["group", "year", "bin"], sort=True)]
    cells = [cells[i] for i in r.permutation(len(cells))]             # who gets one post more is random
    total = N_BOTH + 2 * N_ALONE
    n = allocate([len(d) for d in cells], total)
    gy = p.groupby(["group", "year"]).size(); parts = []
    for d, k in zip(cells, n):
        if k:                                    # weight: every group and year sums to the same
            g = d.head(k).copy(); g["weight"] = len(d) / k / gy[(d["group"].iloc[0], d["year"].iloc[0])]; parts.append(g)
    g = pd.concat(parts, ignore_index=True)      # still in cell order: halves and coders spread over the cells
    if len(g) < total:
        sys.exit(f"the pool gives only {len(g)} posts")
    slot = np.array((["both"] * 2 + ["1"] * 3 + ["2"] * 3) * 75)
    for i in range(0, total, 8):
        slot[i:i + 8] = r.permutation(slot[i:i + 8])
    g["who"] = slot; g["half"] = ""
    for w in ("both", "1", "2"):
        i = np.flatnonzero(g["who"] == w); h = np.array((["test", "dev"] if w == "2" else ["dev", "test"]) * (len(i) // 2 + 1))[:len(i)]
        for j in range(0, len(i), 2):
            h[j:j + 2] = r.permutation(h[j:j + 2])
        g.loc[i, "half"] = h
    g["weight"] /= g["weight"].mean(); g = g.iloc[r.permutation(len(g))]
    write_new(p[["id", "score"]], _p(HOME, "pool_scores.csv"))
    write_new(g[["id", "group", "year", "bin", "who", "half", "weight", "text", "raw"]], _p(SHARED, "gold.csv"))
    print("Pool:", len(p), "posts, by score", p["bin"].value_counts().sort_index().tolist(), "| drawn:", g["bin"].value_counts().sort_index().tolist())
    print(pd.crosstab(g["who"], g["half"])); print(pd.crosstab(g["group"], g["year"]))


def step_agree():
    g, dis = gold(settled=False); b = g[g["who"] == "both"]
    k = kappa(b["c1"], b["c2"])
    print(f"Coded by both: {len(b)} | agreement {(b['c1'] == b['c2']).mean():.3f} | Cohen's kappa {k:.3f} (needed: {MIN_KAPPA:.2f})")
    print(f"Political: coder 1 {(b['c1'] == 'political').mean():.2f}, coder 2 {(b['c2'] == 'political').mean():.2f}")
    print(f"To settle together with gold_tool(dir, 3): {int(dis.sum())} posts")
    return k


def step_develop():
    g, _ = gold(); d = g[g["half"] == "dev"].reset_index(drop=True); y, w = d["y"].to_numpy(), d["weight"].to_numpy()
    if min((y == 0).sum(), (y == 1).sum()) < 10:
        sys.exit("fewer than 10 posts of one class in the development half")
    f = folds(y); res, S = {}, {}
    for name in CANDIDATES:
        S[name] = raw_scores(name, d["text"].tolist()); z = np.zeros(len(y), int)
        for j in range(5):                       # threshold and regression learned without the fold they are scored on
            m = fit_candidate(name, S[name][f != j], y[f != j], w[f != j]); z[f == j] = to_score(name, S[name][f == j], m) >= m["threshold"]
        res[name] = macro_f1(y, z, w)
        print(f"{name}: cross-validated macro F1 {res[name]:.3f}")
    best = max(CANDIDATES, key=lambda c: res[c]); m = fit_candidate(best, S[best], y, w)
    write_new({"candidate": best, "cv_f1": res, "n_dev": len(y), **m}, _p(SHARED, "model.json"))
    print(f"Chosen: {best}, threshold {m['threshold']:.3f}. Saved; the test half has not been used.")


def load_model():
    with open(_p(SHARED, "model.json")) as h:
        return json.load(h)


def step_test():
    if os.path.exists(_p(SHARED, "result.json")):
        sys.exit("the test half has been used already: result.json holds the result, and there is no second run")
    if not os.path.exists(_p(SHARED, "model.json")):
        sys.exit("run the develop step first")
    m = load_model(); g, _ = gold(); b = g[g["who"] == "both"]; k = kappa(b["c1"], b["c2"])
    t = g[g["half"] == "test"]; y, w = t["y"].to_numpy(), t["weight"].to_numpy()
    s = to_score(m["candidate"], raw_scores(m["candidate"], t["text"].tolist()), m); z = (s >= m["threshold"]).astype(int)
    f1 = macro_f1(y, z, w); r = np.random.default_rng(20261225)
    bs = [macro_f1(y[i], z[i], w[i]) for i in (r.integers(0, len(y), len(y)) for _ in range(2000))]
    nonpol = lambda d: float(np.average(1 - d["y"], weights=d["weight"]))
    share = nonpol(g); go = bool(k >= MIN_KAPPA and f1 >= MIN_F1 and share >= MIN_NONPOL)
    out = {"candidate": m["candidate"], "threshold": m["threshold"], "kappa": k, "n_both": len(b), "test_f1": f1,
           "test_f1_ci": np.quantile(bs, [.025, .975]).tolist(), "test_f1_unweighted": macro_f1(y, z), "n_test": len(y),
           "confusion": {"pol_as_pol": int(((y == 1) & (z == 1)).sum()), "pol_as_not": int(((y == 1) & (z == 0)).sum()),
                         "not_as_pol": int(((y == 0) & (z == 1)).sum()), "not_as_not": int(((y == 0) & (z == 0)).sum())},
           "test_f1_by_group": {a: macro_f1(*(d[c].to_numpy() for c in ("y", "z", "weight"))) for a, d in t.assign(z=z).groupby("group")},
           "nonpolitical_share": share, "nonpolitical_by_group": {a: nonpol(d) for a, d in g.groupby("group")}, "go": go}
    write_new(out, _p(SHARED, "result.json"))
    print(f"kappa {k:.3f} (needed {MIN_KAPPA}) | test macro F1 {f1:.3f} [{out['test_f1_ci'][0]:.3f}, {out['test_f1_ci'][1]:.3f}] (needed {MIN_F1})"
          f" | not political {share:.1%} (needed {MIN_NONPOL:.0%})")
    print("=> GO: test B can be run" if go else "=> NO GO: test B is reported as not feasible")


def label(texts, m):
    return to_score(m["candidate"], raw_scores(m["candidate"], texts), m)


def step_time():
    d = read(_p(HOME, "texts.csv")); u = d["text"].drop_duplicates(); m = load_model()
    label(u.head(8).tolist(), m); x = u.sample(min(1000, len(u)), random_state=1).tolist()      # loads the model first
    t = time.time(); label(x, m); t = time.time() - t
    print(f"{len(x)} posts in {t:.1f} s | {len(u)} different texts would take about {len(u) * t / len(x) / 3600:.1f} hours")


def step_classify():
    f = _p(SHARED, "result.json")
    if not os.path.exists(f) or not json.load(open(f))["go"]:
        sys.exit("the go / no-go rule has not been passed: nothing is classified")
    m = load_model(); d = read(_p(HOME, "texts.csv")); u = d["text"].drop_duplicates().tolist()
    parts = _p(HOME, "parts"); os.makedirs(parts, exist_ok=True); s = []; t0 = time.time()
    for i in range(0, len(u), CHUNK):
        x = u[i:i + CHUNK]; f = _p(parts, f"part_{i // CHUNK:05d}.npy")
        if os.path.exists(f) and len(np.load(f)) == len(x):
            s.append(np.load(f)); continue
        s.append(label(x, m)); np.save(f + ".tmp.npy", s[-1]); os.replace(f + ".tmp.npy", f)
        print(f"{min(i + CHUNK, len(u))} of {len(u)} texts, {(time.time() - t0) / 60:.0f} minutes", flush=True)
    s = pd.Series(np.concatenate(s), index=u); d["score"] = d["text"].map(s); d["political"] = (d["score"] >= m["threshold"]).astype(int)
    write_new(d[["id", "score", "political"]], _p(HOME, "labels.csv"))
    print("Share political by group:"); print(d.groupby("group")["political"].agg(["size", "mean"]).round(3))


STEPS = {k[5:]: v for k, v in list(globals().items()) if k.startswith("step_")}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in STEPS:
        sys.exit("usage: classify_political.py " + "|".join(STEPS))
    STEPS[sys.argv[1]]()
