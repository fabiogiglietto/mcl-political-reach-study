# =============================================================================
# R3.9 audit coding tool (plan_v2.md step 5). Runs in the SRE, R kernel.
#
# audit_tool(dir, coder) shows one coder the AUDIT_N Pages drawn by
# comparison_pages_v2.R (dir/audit.csv) with their five most-viewed T0 posts
# (dir/audit_posts.rds), as an interactive page in the notebook output. Each
# decision ("ok" = not political, "political") is saved at once to
# dir/audit_coder<k>.csv through the Jupyter contents API, and to the
# browser's storage as a backup. A coder sees only their own codes.
#
# audit_results(dir) merges both coders' files into the coder1/coder2 columns
# of dir/audit.csv (the format comparison_pages_v2.R reads) and prints only
# aggregates: Pages coded, agreement, Cohen's kappa, share flagged.
#
# Why notebook output and not an .html file: in the SRE, Jupyter's /files/
# route does not load (the secure browser times out), so an .html file cannot
# be opened in a tab or in JupyterLab's HTML viewer. HTML output of a cell runs
# in the JupyterLab page itself, where the contents API accepts PUT (verified
# 15 Dec 2026).
# =============================================================================

suppressMessages({library(dplyr); library(readr); library(jsonlite)})

.audit_code_file <- function(dir, coder) file.path(dir, sprintf("audit_coder%d.csv", coder))

.read_codes <- function(f) {
  if (!file.exists(f)) return(tibble(id = character(), code = character(), note = character(), coded_at = character()))
  read_csv(f, col_types = cols(.default = col_character()), na = "")
}

audit_tool <- function(dir, coder) {
  stopifnot(coder %in% c(1, 2), file.exists(file.path(dir, "audit.csv")),
            file.exists(file.path(dir, "audit_posts.rds")))
  dir <- normalizePath(dir)
  home <- normalizePath("~")
  if (!startsWith(dir, paste0(home, "/"))) stop("dir must be under ", home, " (the Jupyter root)")
  rel_dir <- substring(dir, nchar(home) + 2)

  aud <- read_csv(file.path(dir, "audit.csv"), col_types = cols(.default = col_character()), na = "")
  posts <- readRDS(file.path(dir, "audit_posts.rds"))
  posts <- as.data.frame(posts)
  views_col <- intersect(c("statistics.views", "views"), names(posts))
  if (!length(views_col) && "statistics" %in% names(posts) && is.data.frame(posts$statistics))
    posts$views_x <- posts$statistics$views else posts$views_x <- if (length(views_col)) posts[[views_col[1]]] else NA
  if (!"text" %in% names(posts)) posts$text <- NA_character_

  pages <- lapply(seq_len(nrow(aud)), function(i) {
    p <- posts[!is.na(posts$surface_id) & posts$surface_id == aud$id[i], , drop = FALSE]
    p <- p[!(is.na(p$text) & is.na(p$views_x)), , drop = FALSE]
    list(id = aud$id[i], name = aud$name[i],
         categories = if ("categories" %in% names(aud)) aud$categories[i] else "",
         posts = lapply(seq_len(nrow(p)), function(j)
           list(text = if (is.na(p$text[j])) "" else as.character(p$text[j]),
                views = suppressWarnings(as.numeric(p$views_x[j])))))
  })
  prev <- .read_codes(.audit_code_file(dir, coder))
  data <- list(coder = coder, dir = rel_dir, file = sprintf("audit_coder%d.csv", coder),
               key = paste0("r39_audit::", rel_dir, "::coder", coder),
               pages = pages,
               codes = setNames(lapply(seq_len(nrow(prev)), function(i)
                 list(code = prev$code[i], note = prev$note[i], at = prev$coded_at[i])), prev$id))
  json <- toJSON(data, auto_unbox = TRUE, null = "null", na = "null")
  json <- gsub("</", "<\\/", json, fixed = TRUE)          # cannot close the script tag
  uid <- paste0("r39a", as.integer(runif(1, 1e6, 9e6)))
  html <- gsub("__UID__", uid, .audit_html, fixed = TRUE)
  html <- sub("__DATA__", json, html, fixed = TRUE)
  if (requireNamespace("IRdisplay", quietly = TRUE)) IRdisplay::display_html(html) else invisible(html)
}

kappa2 <- function(a, b) {                        # Cohen's kappa, two coders
  lv <- union(a, b); po <- mean(a == b)
  pe <- sum(sapply(lv, \(l) mean(a == l) * mean(b == l)))
  if (pe == 1) NA_real_ else (po - pe) / (1 - pe)
}

audit_results <- function(dir) {
  aud <- read_csv(file.path(dir, "audit.csv"), col_types = cols(.default = col_character()), na = "")
  c1 <- .read_codes(.audit_code_file(dir, 1)); c2 <- .read_codes(.audit_code_file(dir, 2))
  aud$coder1 <- c1$code[match(aud$id, c1$id)]
  aud$coder2 <- c2$code[match(aud$id, c2$id)]
  write_csv(aud, file.path(dir, "audit.csv"), na = "")
  both <- filter(aud, !is.na(coder1), !is.na(coder2))
  cat("Pages:", nrow(aud), "| coded by coder 1:", sum(!is.na(aud$coder1)),
      "| by coder 2:", sum(!is.na(aud$coder2)), "| by both:", nrow(both), "\n")
  if (nrow(both)) {
    cat("Flagged political by coder 1:", round(mean(both$coder1 == "political"), 3),
        "| by coder 2:", round(mean(both$coder2 == "political"), 3),
        "| by either:", round(mean(both$coder1 == "political" | both$coder2 == "political"), 3),
        "| by both:", round(mean(both$coder1 == "political" & both$coder2 == "political"), 3), "\n")
    cat("Agreement:", round(mean(both$coder1 == both$coder2), 3),
        "| Cohen's kappa:", round(kappa2(both$coder1, both$coder2), 3), "\n")
    cat("Protocol: Pages both coders flag are removed; if either coder flags more than",
        "about 10%, stop and tighten the rules before collecting.\n")
  }
  cat("Wrote coder1/coder2 into", file.path(dir, "audit.csv"), "\n")
  invisible(aud)
}

.audit_html <- r"--(
<div id="__UID__" class="r39a">
<style>
#__UID__ { font: 14px/1.45 system-ui, -apple-system, "Segoe UI", sans-serif; color: #1f2328; max-width: 980px; }
#__UID__ * { box-sizing: border-box; }
#__UID__ .bar { display: flex; flex-wrap: wrap; gap: 12px; align-items: center; justify-content: space-between;
  padding: 10px 14px; background: #f6f8fa; border: 1px solid #d0d7de; border-radius: 8px; }
#__UID__ .who { font-weight: 600; }
#__UID__ .prog { color: #57606a; }
#__UID__ .save { font-size: 12px; padding: 2px 8px; border-radius: 10px; background: #eaeef2; color: #57606a; }
#__UID__ .save.ok { background: #dafbe1; color: #116329; }
#__UID__ .save.err { background: #ffebe9; color: #a40e26; }
#__UID__ .help { margin: 10px 0; padding: 10px 14px; border-left: 3px solid #0969da; background: #f6f8fa; color: #24292f; }
#__UID__ .chips { display: flex; flex-wrap: wrap; gap: 4px; margin: 10px 0; }
#__UID__ .chip { width: 30px; height: 26px; border: 1px solid #d0d7de; border-radius: 5px; background: #fff;
  font-size: 12px; cursor: pointer; color: #57606a; }
#__UID__ .chip.ok { background: #dafbe1; border-color: #4ac26b; color: #116329; }
#__UID__ .chip.political { background: #ffebe9; border-color: #ff8182; color: #a40e26; }
#__UID__ .chip.cur { outline: 2px solid #0969da; outline-offset: 1px; }
#__UID__ .card { border: 1px solid #d0d7de; border-radius: 8px; padding: 14px 16px; }
#__UID__ h3 { margin: 0 0 2px; font-size: 18px; }
#__UID__ .meta { color: #57606a; font-size: 12px; margin-bottom: 10px; }
#__UID__ .post { border-top: 1px solid #eaeef2; padding: 10px 0; }
#__UID__ .post .v { font-size: 12px; color: #57606a; margin-bottom: 4px; }
#__UID__ .post .t { white-space: pre-wrap; word-wrap: break-word; max-height: 9.5em; overflow: hidden; }
#__UID__ .post .t.open { max-height: none; }
#__UID__ .more { font-size: 12px; color: #0969da; background: none; border: 0; padding: 0; cursor: pointer; }
#__UID__ .none { color: #57606a; font-style: italic; padding: 10px 0; }
#__UID__ .act { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; margin-top: 12px; }
#__UID__ button.b { font: inherit; padding: 7px 14px; border-radius: 6px; border: 1px solid #d0d7de;
  background: #f6f8fa; cursor: pointer; }
#__UID__ button.b:hover { background: #eaeef2; }
#__UID__ button.b.ok.on { background: #1f883d; border-color: #1f883d; color: #fff; }
#__UID__ button.b.political.on { background: #cf222e; border-color: #cf222e; color: #fff; }
#__UID__ .note { flex: 1 1 260px; font: inherit; padding: 6px 8px; border: 1px solid #d0d7de; border-radius: 6px; }
#__UID__ .nav { margin-left: auto; display: flex; gap: 6px; }
#__UID__ .done { margin-top: 10px; padding: 10px 14px; background: #dafbe1; border-radius: 8px; color: #116329; display: none; }
</style>
<div class="bar"><span class="who"></span><span class="prog"></span><span class="save">not saved yet</span></div>
<div class="help">For each Page, read its most-viewed posts from before the policy period and decide whether
the <b>Page</b> regularly carries political or social-issue content: parties, elections, government, policy,
activism. One political post among entertainment is not enough; judge the Page as a whole. Code on your own:
the other coder's choices are not shown. Every click is saved to the shared folder.</div>
<div class="chips"></div>
<div class="card">
  <h3 class="nm"></h3><div class="meta"></div><div class="posts"></div>
  <div class="act">
    <button class="b ok" data-code="ok">Not political</button>
    <button class="b political" data-code="political">Political</button>
    <input class="note" placeholder="Optional note (why, or doubts)">
    <span class="nav"><button class="b prev">&#8592; Previous</button><button class="b next">Next &#8594;</button></span>
  </div>
</div>
<div class="done">All Pages coded. You can still change any of them; the file is updated at once.</div>
<script>
(function () {
  const D = __DATA__;
  const root = document.getElementById("__UID__");
  const $ = s => root.querySelector(s);
  root.addEventListener("keydown", e => e.stopPropagation());   // keep typing away from notebook shortcuts
  let codes = Object.assign({}, D.codes || {});
  try {                                                        // browser backup: keep the newer entry
    const ls = JSON.parse(localStorage.getItem(D.key) || "{}");
    for (const [id, c] of Object.entries(ls)) if (!codes[id] || (c.at || "") > (codes[id].at || "")) codes[id] = c;
  } catch (e) {}
  const N = D.pages.length;
  let cur = D.pages.findIndex(p => !codes[p.id]); if (cur < 0) cur = 0;
  $(".who").textContent = "Coder " + D.coder;
  const fmt = v => v == null || isNaN(v) ? "views not available" : Number(v).toLocaleString() + " views";
  const esc = s => String(s == null ? "" : s);

  function csv() {
    const q = s => '"' + String(s == null ? "" : s).replace(/"/g, '""') + '"';
    const rows = D.pages.filter(p => codes[p.id]).map(p => [p.id, codes[p.id].code, codes[p.id].note || "", codes[p.id].at].map(q).join(","));
    return "id,code,note,coded_at\n" + rows.join("\n") + (rows.length ? "\n" : "");
  }
  async function save() {
    try { localStorage.setItem(D.key, JSON.stringify(codes)); } catch (e) {}
    const st = $(".save");
    try {
      const cfg = document.getElementById("jupyter-config-data");
      const base = cfg ? JSON.parse(cfg.textContent).baseUrl : "/";
      const x = (document.cookie.match(/_xsrf=([^;]+)/) || [])[1] || "";
      const path = (D.dir + "/" + D.file).split("/").map(encodeURIComponent).join("/");
      const r = await fetch(base + "api/contents/" + path, { method: "PUT",
        headers: { "Content-Type": "application/json", "X-XSRFToken": x },
        body: JSON.stringify({ type: "file", format: "text", content: csv() }) });
      if (!r.ok) throw new Error("HTTP " + r.status);
      st.className = "save ok"; st.textContent = "saved to " + D.file + " at " + new Date().toLocaleTimeString();
    } catch (e) {
      st.className = "save err"; st.textContent = "NOT saved to file (" + e.message + "); kept in this browser, rerun the cell later";
    }
  }
  function render() {
    const p = D.pages[cur], c = codes[p.id];
    const done = D.pages.filter(q => codes[q.id]).length;
    $(".prog").textContent = done + " of " + N + " coded";
    const chips = $(".chips"); chips.innerHTML = "";
    D.pages.forEach((q, i) => {
      const b = document.createElement("button");
      b.className = "chip" + (codes[q.id] ? " " + codes[q.id].code : "") + (i === cur ? " cur" : "");
      b.textContent = i + 1; b.title = codes[q.id] ? codes[q.id].code : "not coded";
      b.onclick = () => { cur = i; render(); }; chips.appendChild(b);
    });
    $(".nm").textContent = (cur + 1) + ". " + esc(p.name);
    $(".meta").textContent = "Facebook categories: " + (p.categories || "none") + " · " + p.posts.length + " posts shown";
    const box = $(".posts"); box.innerHTML = "";
    if (!p.posts.length) { const d = document.createElement("div"); d.className = "none";
      d.textContent = "No posts returned for the pre-policy period. Code from the Page name and categories, and add a note."; box.appendChild(d); }
    p.posts.forEach((q, j) => {
      const d = document.createElement("div"); d.className = "post";
      const v = document.createElement("div"); v.className = "v"; v.textContent = "Post " + (j + 1) + " · " + fmt(q.views);
      const t = document.createElement("div"); t.className = "t"; t.textContent = q.text || "(no text: photo or video only)";
      d.appendChild(v); d.appendChild(t);
      if ((q.text || "").length > 500) { const m = document.createElement("button"); m.className = "more"; m.textContent = "show all";
        m.onclick = () => { t.classList.toggle("open"); m.textContent = t.classList.contains("open") ? "show less" : "show all"; }; d.appendChild(m); }
      box.appendChild(d);
    });
    root.querySelectorAll("button.b[data-code]").forEach(b => b.classList.toggle("on", !!c && c.code === b.dataset.code));
    $(".note").value = c ? (c.note || "") : "";
    $(".prev").disabled = cur === 0; $(".next").disabled = cur === N - 1;
    $(".done").style.display = done === N ? "block" : "none";
  }
  root.querySelectorAll("button.b[data-code]").forEach(b => b.onclick = () => {
    const p = D.pages[cur];
    codes[p.id] = { code: b.dataset.code, note: $(".note").value, at: new Date().toISOString() };
    save();
    const nxt = D.pages.findIndex((q, i) => i > cur && !codes[q.id]);
    if (nxt >= 0) cur = nxt; render();
  });
  $(".note").onchange = () => { const p = D.pages[cur];
    if (codes[p.id]) { codes[p.id].note = $(".note").value; codes[p.id].at = new Date().toISOString(); save(); } };
  $(".prev").onclick = () => { if (cur > 0) { cur--; render(); } };
  $(".next").onclick = () => { if (cur < N - 1) { cur++; render(); } };
  render();
  if (Object.keys(codes).length) save();                       // re-sync the file with any browser-only codes
})();
</script>
</div>
)--"
