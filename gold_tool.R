# =============================================================================
# Hand-coding page for causal test B (plan_it_v3.md). Runs in the SRE, R kernel.
#
#   source("gold_tool.R"); gold_tool("~/shared/itapol/r39_comparison/v3/content", coder = 1)
#
# Coder 1 and coder 2 see their own 375 posts of gold.csv, in the drawn order,
# without author, group, date, views, the classifier's score or the other coder's
# codes. Coder 3 is both together: the posts coded differently, with both codes,
# to be settled in discussion (after `classify_political.py agree`).
# Every click is saved to gold_coder<k>.csv through the Jupyter contents API (as
# in audit_tool.R, verified in the SRE) and in the browser as a backup.
# =============================================================================
suppressMessages({library(dplyr); library(readr); library(jsonlite)})

.gold_csv <- function(f) if (file.exists(f)) read_csv(f, col_types = cols(.default = col_character()), na = character()) else NULL

gold_data <- function(dir, coder) {                       # what the page of one coder contains
  stopifnot("coder must be 1, 2 or 3 (3 = both together)" = coder %in% 1:3, "gold.csv not found in dir" = file.exists(file.path(dir, "gold.csv")))
  g <- .gold_csv(file.path(dir, "gold.csv")); f <- function(k) file.path(dir, sprintf("gold_coder%d.csv", k))
  hint <- rep("", nrow(g))
  if (coder == 3) {
    a <- .gold_csv(f(1)); b <- .gold_csv(f(2)); g <- g[g$who == "both", ]
    if (is.null(a) || is.null(b) || !all(g$id %in% a$id & g$id %in% b$id)) stop("both coders must finish the 150 common posts first")
    ca <- a$code[match(g$id, a$id)]; cb <- b$code[match(g$id, b$id)]
    g <- g[ca != cb, ]; hint <- paste0("Coder 1: ", ca, " \u00b7 Coder 2: ", cb)[ca != cb]
  } else { g <- g[g$who %in% c("both", as.character(coder)), ]; hint <- rep("", nrow(g)) }
  prev <- .gold_csv(f(coder))
  list(coder = coder, file = basename(f(coder)),
       posts = lapply(seq_len(nrow(g)), function(i) list(id = g$id[i], text = g$raw[i], hint = hint[i])),
       codes = if (is.null(prev)) setNames(list(), character(0)) else
         setNames(lapply(seq_len(nrow(prev)), function(i) list(code = prev$code[i], note = prev$note[i], at = prev$coded_at[i])), prev$id))
}

gold_html <- function(dir, coder, rel_dir) {
  d <- gold_data(dir, coder); d$dir <- rel_dir; d$key <- paste0("gold_v3::", rel_dir, "::coder", coder)
  json <- gsub("</", "<\\/", toJSON(d, auto_unbox = TRUE), fixed = TRUE)          # cannot close the script tag
  uid <- paste0("gold", as.integer(runif(1, 1e6, 9e6)))
  p <- strsplit(gsub("__UID__", uid, .gold_html, fixed = TRUE), "__DATA__", fixed = TRUE)[[1]]
  paste0(p[1], json, p[2])
}

gold_tool <- function(dir, coder) {
  dir <- normalizePath(dir); home <- normalizePath("~")
  if (!startsWith(dir, paste0(home, "/"))) stop("dir must be under ", home, " (the Jupyter root)")
  IRdisplay::display_html(gold_html(dir, coder, substring(dir, nchar(home) + 2)))
}

.gold_html <- r"--(
<div id="__UID__" tabindex="0">
<style>
#__UID__ { font: 15px/1.5 system-ui, -apple-system, "Segoe UI", sans-serif; color: #1f2328; background: #fff; max-width: 860px; outline: none; padding: 4px; }
#__UID__ * { box-sizing: border-box; }
#__UID__ .bar { display: flex; flex-wrap: wrap; gap: 12px; align-items: center; justify-content: space-between; padding: 10px 14px; background: #f6f8fa; border: 1px solid #d0d7de; border-radius: 8px; }
#__UID__ .who { font-weight: 600; } #__UID__ .prog, #__UID__ .hint { color: #57606a; }
#__UID__ .save { font-size: 13px; padding: 2px 8px; border-radius: 10px; background: #eaeef2; }
#__UID__ .save.ok { background: #dafbe1; color: #116329; } #__UID__ .save.err { background: #ffebe9; color: #a40e26; }
#__UID__ details { margin: 10px 0; padding: 8px 14px; background: #f6f8fa; border-radius: 8px; } #__UID__ summary { cursor: pointer; font-weight: 600; }
#__UID__ .card { border: 1px solid #d0d7de; border-radius: 8px; padding: 14px 16px; }
#__UID__ .t { white-space: pre-wrap; overflow-wrap: anywhere; min-height: 130px; max-height: 380px; overflow-y: auto; margin: 8px 0 14px; }
#__UID__ .act { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
#__UID__ button { font: inherit; padding: 8px 14px; border-radius: 6px; border: 1px solid #8c959f; background: #f6f8fa; color: #1f2328; cursor: pointer; }
#__UID__ button:disabled { opacity: .45; cursor: default; }
#__UID__ button.on { background: #0550ae; border-color: #0550ae; color: #fff; }
#__UID__ .note { flex: 1 1 200px; font: inherit; padding: 7px 8px; border: 1px solid #8c959f; border-radius: 6px; }
#__UID__ .nav { display: flex; gap: 8px; margin-top: 12px; }
#__UID__ .done { margin-top: 10px; padding: 10px 14px; background: #dafbe1; border-radius: 8px; color: #116329; display: none; }
</style>
<div class="bar"><span class="who"></span><span class="prog"></span><span class="save">not saved yet</span></div>
<details open><summary>Is this post political?</summary>
<p><b>Political</b>: the text is about laws, elections or social topics. This includes government, parliament, parties and
politicians' public activity (votes, rallies, interviews on political matters), and public debate on work, taxes, health, school,
migration, security, justice, rights, environment or international affairs.</p>
<p><b>Not political</b>: greetings, condolences, anniversaries, sport, culture, family, places or food, when the text makes no
political point.</p>
<p>Judge only what is written, not who may have written it. If a post does both, it is political. Code on your own and do not
discuss single posts until both have finished. Keys: <b>1</b> political, <b>2</b> not political, arrows to move.</p></details>
<div class="card">
  <div class="hint"></div><div class="t"></div>
  <div class="act"><button data-code="political">1 &middot; Political</button><button data-code="not">2 &middot; Not political</button>
  <input class="note" aria-label="Optional note" placeholder="Optional note"></div>
  <div class="nav"><button class="prev">&#8592; Previous</button><button class="next">Next &#8594;</button><button class="first">First not coded</button></div>
</div>
<div class="done">All posts coded. You can still change any of them; the file is updated at once.</div>
<script>
(function () {
  const D = __DATA__;
  const root = document.getElementById("__UID__"), $ = s => root.querySelector(s), P = D.posts, N = P.length;
  let codes = Object.assign({}, D.codes || {});
  try {                                                        // browser backup: keep the newer entry
    const ls = JSON.parse(localStorage.getItem(D.key) || "{}");
    for (const [id, c] of Object.entries(ls)) if (!codes[id] || (c.at || "") > (codes[id].at || "")) codes[id] = c;
  } catch (e) {}
  const todo = () => P.findIndex(p => !codes[p.id]);
  let cur = Math.max(todo(), 0), busy = false, again = false;
  $(".who").textContent = D.coder === 3 ? "Both coders together" : "Coder " + D.coder;
  function csv() {
    const q = s => '"' + String(s == null ? "" : s).replace(/"/g, '""') + '"';
    return "id,code,note,coded_at\n" + P.filter(p => codes[p.id]).map(p => [p.id, codes[p.id].code, codes[p.id].note, codes[p.id].at].map(q).join(",") + "\n").join("");
  }
  async function save() {                                      // one request at a time, the last state always wins
    try { localStorage.setItem(D.key, JSON.stringify(codes)); } catch (e) {}
    if (busy) { again = true; return; }
    busy = true; const st = $(".save");
    try {
      const cfg = document.getElementById("jupyter-config-data"), base = cfg ? JSON.parse(cfg.textContent).baseUrl : "/";
      const x = (document.cookie.match(/_xsrf=([^;]+)/) || [])[1] || "";
      const r = await fetch(base + "api/contents/" + (D.dir + "/" + D.file).split("/").map(encodeURIComponent).join("/"), { method: "PUT",
        headers: { "Content-Type": "application/json", "X-XSRFToken": x }, body: JSON.stringify({ type: "file", format: "text", content: csv() }) });
      if (!r.ok) throw new Error("HTTP " + r.status);
      st.className = "save ok"; st.textContent = "saved at " + new Date().toLocaleTimeString();
    } catch (e) { st.className = "save err"; st.textContent = "NOT saved to file (" + e.message + "); kept in this browser, rerun the cell later"; }
    busy = false; if (again) { again = false; save(); }
  }
  function render() {
    const n = P.filter(p => codes[p.id]).length;
    $(".prog").textContent = N ? "Post " + (cur + 1) + " of " + N + " \u00b7 " + n + " coded" : "Nothing to settle";
    $(".card").style.display = N ? "block" : "none"; $(".done").style.display = N && n === N ? "block" : "none";
    if (!N) return;
    const p = P[cur], c = codes[p.id];
    $(".t").textContent = p.text; $(".t").scrollTop = 0; $(".hint").textContent = p.hint || "";
    root.querySelectorAll("button[data-code]").forEach(b => { const on = !!c && c.code === b.dataset.code; b.classList.toggle("on", on); b.setAttribute("aria-pressed", on); });
    $(".note").value = c ? (c.note || "") : "";
    $(".prev").disabled = cur === 0; $(".next").disabled = cur === N - 1; $(".first").disabled = n === N;
  }
  const go = i => { cur = Math.min(Math.max(i, 0), N - 1); render(); };
  function code(v) {
    if (!N) return;
    codes[P[cur].id] = { code: v, note: $(".note").value, at: new Date().toISOString() }; save();
    go(cur + 1); root.focus({ preventScroll: true });
  }
  root.querySelectorAll("button[data-code]").forEach(b => b.onclick = () => code(b.dataset.code));
  $(".note").onchange = () => { const c = codes[P[cur].id]; if (c) { c.note = $(".note").value; c.at = new Date().toISOString(); save(); } };
  $(".prev").onclick = () => go(cur - 1); $(".next").onclick = () => go(cur + 1); $(".first").onclick = () => go(todo());
  root.addEventListener("keydown", e => {
    e.stopPropagation();                                       // keep keys away from the notebook's shortcuts
    if (e.target === $(".note") || e.ctrlKey || e.metaKey || e.altKey || e.repeat) return;
    const k = { "1": () => code("political"), "2": () => code("not"), ArrowLeft: () => go(cur - 1), ArrowRight: () => go(cur + 1) }[e.key];
    if (k) { e.preventDefault(); k(); }
  });
  render(); if (Object.keys(codes).length) save();             // writes back codes kept only in the browser
})();
</script>
</div>
)--"
