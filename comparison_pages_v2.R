# =============================================================================
# Non-political comparison Pages, discovery (steps 1-5 of plan_v2.md)
# R3.9, "When Platforms Demote Politics", Media and Communication 13549 (BR),
# and the Italian MPs paper (IT). Same procedure; country settings below.
#
# Runs inside Meta's SRE (R kernel, reticulate, MCL API v6.0). It calls only
# sync `preview`, `estimate` and `budgets` endpoints. Page lookups and
# estimates cost no budget; post previews count the rows they return
# (query usage rose about 1,000 per 50 five-post previews, 14 Dec 2026), so
# steps 1-5 cost about 1,000 rows. It contains NO client$post() call, so it
# cannot submit an async job. Collection is in collect_v2.R.
#
# The frame is built OUTSIDE the SRE by frame_wikidata.R (Wikidata items with
# a Facebook username, ranked by 2020 Wikipedia pageviews), imported in the
# Content Library UI as one producer list per country, and given an API list
# ID there. Before running, paste into a notebook cell (cells survive the
# monthly wipe; files do not) COUNTRY, LIST_ID and the contents of
# data/frame/rank_{IT,BR}.R written by frame_wikidata.R:
#   RANK_USERNAMES the usernames ranked by 2020 Wikipedia pageviews
#   RANK_FAMILY    the Wikidata family of each (music, sport, entertainment,
#                  brand, culture, screen, drop)
#
# No hand screening by default. Pages are kept on their public Wikidata
# family plus their MCL categories; ambiguous Pages are excluded, not coded.
# Two coders only audit a random 50 kept Pages (step 5) to report how often
# the automatic rule lets a political Page through.
#
# Why not discover Pages inside MCL: a posts search needs one of q, link,
# post_ids or surface_ids, and a Pages search needs q or page_ids, even with
# country and category filters (subcode 3790086). The UI refuses a keyword-free
# search too, so an API search ID cannot carry one either [all verified
# 2026-12-14]. A country-wide, keyword-free sample of Pages is not reachable.
#
# Every step caches to OUT_DIR, so a rerun skips finished work. The SRE wipes
# OUT_DIR on the 1st of the month: step 5 prints FINAL_IDS as R code for a cell.
# =============================================================================

if (!exists("COUNTRY")) COUNTRY <- "BR"        # "IT" or "BR"
if (!exists("OUT_ROOT")) OUT_ROOT <- "comparison_pages"

library(jsonlite)
library(dplyr)
library(tidyr)
library(purrr)
library(readr)

OUT_DIR <- file.path(OUT_ROOT, COUNTRY)
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

# Study window and phases per country: UTC, complete Sunday-to-Saturday weeks,
# breakpoints as in each paper. BR: the MoC manuscript. IT: the Italian paper
# (config/italy_config.yaml; study period 2021-01-01 to 2025-11-30 trimmed to
# complete weeks, as notebooks/02_data_cleaning.ipynb does).
STUDY <- list(
  BR = list(window = c("2021-01-03", "2025-12-27"),
            breaks = c("2021-09-26", "2023-04-30", "2025-03-09")),
  IT = list(window = c("2021-01-03", "2025-11-29"),
            breaks = c("2021-09-19", "2023-01-01", "2025-03-09")))
stopifnot("COUNTRY must be IT or BR" = COUNTRY %in% names(STUDY))
study_phases <- function(s) {
  b <- as.Date(s$breaks); w <- as.Date(s$window)
  tibble(phase = paste0("T", 0:3), start = c(w[1], b), end = c(b - 1, w[2]))
}
WINDOW_START <- as.POSIXct(paste(STUDY[[COUNTRY]]$window[1], "00:00:00"), tz = "UTC")
WINDOW_END   <- as.POSIXct(paste(STUDY[[COUNTRY]]$window[2], "23:59:59"), tz = "UTC")
PHASES <- study_phases(STUDY[[COUNTRY]])

# --- Client ------------------------------------------------------------------
if (!exists("client")) {
  library(reticulate)
  client <- import("metacontentlibraryapi")$MetaContentLibraryAPIClient
}
client$set_default_version("6.0")              # pinned: the paper cites v6.0

# --- ID-safe parsing (mcl-api skill, languages/r/ids.md) ----------------------
# v1 skipped mcl_quote_ids(). Without it, jsonlite's bigint_as_char turns a
# column that mixes IDs above and below 2^53 into "1e+15"-style strings.
MCL_ID_PATTERN <- "(^|[._])ids?$"
mcl_fix_ids <- function(x, name = "") {
  if (is.data.frame(x)) { x[] <- Map(mcl_fix_ids, x, names(x)); return(x) }
  if (is.list(x)) {
    nms <- names(x); if (is.null(nms)) nms <- rep(name, length(x))
    x[] <- Map(mcl_fix_ids, x, nms); return(x)
  }
  if (grepl(MCL_ID_PATTERN, name) && is.numeric(x)) {
    out <- rep(NA_character_, length(x)); ok <- !is.na(x)
    out[ok] <- sprintf("%.0f", x[ok]); return(out)
  }
  x
}
mcl_quote_ids <- function(txt) {
  txt <- gsub('("[A-Za-z_]*id"\\s*:\\s*)(-?[0-9]{15,})', '\\1"\\2"', txt, perl = TRUE)
  m <- gregexpr('"[A-Za-z_]*ids"\\s*:\\s*\\[[^]]*\\]', txt, perl = TRUE)
  regmatches(txt, m) <- lapply(regmatches(txt, m), function(s)
    gsub('(?<![0-9"])(-?[0-9]{15,})(?![0-9"])', '"\\1"', s, perl = TRUE))
  txt
}
mcl_fromJSON <- function(txt) {
  if (length(txt) == 1 && !grepl("^\\s*[\\[{]", txt) && file.exists(txt))
    txt <- paste(readLines(txt, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  mcl_fix_ids(fromJSON(mcl_quote_ids(txt), flatten = TRUE, bigint_as_char = TRUE))
}
safe_get_data <- function(parsed) {
  if (!is.null(parsed$data) && is.data.frame(parsed$data) && nrow(parsed$data) > 0) parsed$data else NULL
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

# --- Sync calls: paced at <= 60/min, retried with backoff ---------------------
.last_call <- Sys.time() - 10
mcl_get <- function(path, params = NULL, tries = 4L) {
  for (k in seq_len(tries)) {
    wait <- 1.05 - as.numeric(difftime(Sys.time(), .last_call, units = "secs"))
    if (wait > 0) Sys.sleep(wait)
    .last_call <<- Sys.time()
    res <- tryCatch(
      if (is.null(params)) client$get(path = path) else client$get(path = path, params = params),
      error = function(e) e)
    if (!inherits(res, "error")) return(mcl_fromJSON(res$text))
    msg <- conditionMessage(res)
    if (k == tries || grepl("3790057|3790088|3790086|Invalid parameter|Missing required", msg))
      stop(path, " failed: ", msg, call. = FALSE)      # not transient: do not retry
    cat("  retry", k, "after error:", substr(msg, 1, 120), "\n"); flush.console()
    Sys.sleep(c(5, 20, 60)[k])
  }
}

read_budget <- function() {
  b <- mcl_get("budgets")$queries
  tibble(time = Sys.time(), total_usage = as.numeric(b$total_usage),
         max_usage_limit = as.numeric(b$max_usage_limit))
}

# --- Time helpers: UTC throughout ---------------------------------------------
# v1 used the country's local day. The docs say since/until are UTC; the paper
# builds weeks with as.Date(creation_time) (UTC). UTC days also avoid the
# 23- and 25-hour days at DST changes (Italy: 28 Mar 2021).
epoch <- function(t) as.integer(t)
day_window <- function(d) {
  s <- as.POSIXct(paste(d, "00:00:00"), tz = "UTC")
  c(since = epoch(s), until = epoch(s) + 86399L)
}
parse_mcl_time <- function(x) {
  if (is.numeric(x)) return(as.POSIXct(x, origin = "1970-01-01", tz = "UTC"))
  x <- as.character(x)
  t <- as.POSIXct(substr(x, 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
  off <- regmatches(x, regexec("([+-])([0-9]{2}):?([0-9]{2})$", x))
  sec <- vapply(off, function(m) if (length(m) == 4)
    (if (m[2] == "-") -1 else 1) * (as.numeric(m[3]) * 3600 + as.numeric(m[4]) * 60) else 0, 0)
  t - sec
}

PAGE_FIELDS <- "id,name,username,page_categories,follower_count,about,description,verification_status,creation_date"
PAGE_FIELDS_TRANSPARENCY <- paste0(PAGE_FIELDS, ",page_transparency{has_run_political_ads}")   # served [verified 2026-12-14]

# page_categories -> list of character vectors, whatever shape MCL returns.
cat_labels <- function(el) {
  if (is.null(el) || length(el) == 0) return(character())
  if (is.data.frame(el)) {
    col <- intersect(c("name", "label", "category", "title"), names(el))[1]
    if (is.na(col)) col <- names(el)[1]
    el <- el[[col]]
  }
  if (is.list(el)) return(unlist(lapply(el, cat_labels), use.names = FALSE))
  out <- trimws(as.character(el))
  out[!is.na(out) & nzchar(out)]
}
normalise_categories <- function(pages) {
  if (!"page_categories" %in% names(pages)) {
    warning("page_categories absent from the response: every page goes to the hand screen")
    pages$page_categories <- vector("list", nrow(pages))
  }
  col <- pages$page_categories
  pages$cats <- lapply(col, cat_labels)
  pages
}


# =============================================================================
# Inputs pasted from the notebook (see header).
# =============================================================================
if (!exists("LIST_ID")) LIST_ID <- c(IT = "2026-12-14-fqfl", BR = "2026-12-14-ghue")[[COUNTRY]]
if (!exists("RANK_USERNAMES")) stop("paste RANK_USERNAMES from data/frame/rank_", COUNTRY,
                                    ".R into a cell first")
if (!exists("RANK_FAMILY")) stop("paste RANK_FAMILY from data/frame/rank_", COUNTRY,
                                 ".R into a cell first")
stopifnot("LIST_ID must be an API list ID (YYYY-MM-DD-xxxx)" =
            is.character(LIST_ID) && grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z-]+$", LIST_ID),
          "RANK_USERNAMES must be a character vector" =
            is.character(RANK_USERNAMES) && length(RANK_USERNAMES) > 0,
          "RANK_FAMILY must match RANK_USERNAMES" =
            is.character(RANK_FAMILY) && length(RANK_FAMILY) == length(RANK_USERNAMES))

# =============================================================================
# Step 1: read the producer list. Facebook lists hold Pages and profiles; the
# comparison group is Pages only (profiles have no categories to screen).
# =============================================================================
list_file <- file.path(OUT_DIR, "producer_list.rds")
if (!file.exists(list_file)) {
  pl <- mcl_get(paste0("lists/producers/", LIST_ID))
  saveRDS(pl, list_file)
}
pl <- readRDS(list_file)
producers <- pl$producers
if (!is.data.frame(producers) || nrow(producers) == 0) stop("producer list ", LIST_ID, " is empty")
stopifnot("producer ids must be character" = is.character(producers$id))
cat("List", LIST_ID, "(", pl$name %||% "", "):", nrow(producers), "producers\n")
print(count(producers, type))                      # aggregate only
page_ids <- unique(producers$id[tolower(producers$type) == "page"])

# =============================================================================
# Step 2: Page metadata and categories (batches of 100; the cap is 250).
# page_categories is a list of plain strings; page_transparency is served and
# has_run_political_ads parses as logical [verified 2026-12-14].
# =============================================================================
lookup_pages <- function(ids) {
  f <- file.path(OUT_DIR, "pages.rds")
  if (file.exists(f)) {
    have <- readRDS(f)
    if (all(ids %in% have$looked_up)) return(have$pages)
  }
  pages <- split(ids, ceiling(seq_along(ids) / 100)) |>
    map(\(b) safe_get_data(mcl_get("facebook/pages/preview",
          list("page_ids" = as.list(b), "fields" = PAGE_FIELDS_TRANSPARENCY, "limit" = 100L)))) |>
    compact() |> list_rbind()
  saveRDS(list(pages = pages, looked_up = ids), f)
  pages
}
pages <- lookup_pages(page_ids) |> normalise_categories()
not_returned <- setdiff(page_ids, pages$id)
cat(length(not_returned), "list Pages not returned by pages/preview; dropped and counted",
    "in the flow diagram\n")

# =============================================================================
# Step 3: rank by 2020 Wikipedia pageviews (the order of RANK_USERNAMES) and
# classify, with no hand coding.
#   drop   - Wikidata family "drop" (pundits, clergy, armed forces, unions,
#            charities...), or any MCL category on DROP / matching DROP_PATTERN
#   keep   - Wikidata family music, sport, entertainment, brand or culture,
#            and no MCL category on DROP or SCREEN_CATS
#   screen - everything else: Wikidata "screen" (news anchors, academics,
#            universities, public bodies, places), a SCREEN_CATS category, or
#            a Page not matched to the ranking. Excluded, not coded.
# Pages that have run political or social-issue ads are kept and flagged:
# the analysis drops them in a robustness check.
# Pages are matched to the ranking by username. A Page imported through an
# old-style or numeric URL may not match; it has no family and is excluded.
# =============================================================================
rank_tbl <- tibble(username = tolower(RANK_USERNAMES), wiki_rank = seq_along(RANK_USERNAMES),
                   family = RANK_FAMILY) |>
  distinct(username, .keep_all = TRUE)
pages <- pages |>
  mutate(username_l = tolower(if ("username" %in% names(pages)) username else NA_character_)) |>
  left_join(rank_tbl, by = c("username_l" = "username"))
cat(sum(is.na(pages$wiki_rank)), "of", nrow(pages), "Pages not matched to the ranking by",
    "username: excluded\n")
pages$wiki_rank[is.na(pages$wiki_rank)] <- length(RANK_USERNAMES) + 1L

category_values <- tibble(category = unlist(pages$cats)) |> count(category, sort = TRUE)
print(category_values, n = 200)
write_csv(category_values, file.path(OUT_DIR, "category_values.csv"))  # labels + counts only

KEEP_FAMILIES <- c("music", "sport", "entertainment", "brand", "culture")
DROP <- c("Politician", "Political Party", "Political Organization",
          "Political Candidate", "Government Official", "Government Organization",
          "Public & Government Service", "News & Media Website", "Media/News Company",
          "Newspaper", "Magazine", "Journalist", "News Personality", "TV Channel",
          "Radio Station", "Broadcasting & Media Production Company",
          "Nonprofit Organization", "Non-Governmental Organization (NGO)",
          "Community Organization", "Cause", "Religious Organization", "Church")
DROP_PATTERN <- paste0("politic|government|governo|parlament|deputad|senador|vereador|",
                       "news|not[ií]cia|journalis|jornal|giornal|party|partido|partito|",
                       "candidat|ngo\\b|nonprofit|non-profit|ong\\b|\\bcause\\b|church|",
                       "igreja|chiesa|relig|advoca|activis|ativis|attivis|labor union|",
                       "armed forces|law enforcement")
# Kept families whose MCL category signals political talk or satire: excluded
# ("Comedian": Brazilian humor Pages are a known political channel; "TV Show":
# includes political talk shows).
SCREEN_CATS <- c("Comedian", "TV Show", "Talk Show", "Interest")
norm <- function(x) tolower(trimws(x))

classified <- pages |>
  transmute(id, name, wiki_rank, family, follower_count = as.numeric(follower_count),
            political_ads = if ("page_transparency.has_run_political_ads" %in% names(pages))
              as.logical(page_transparency.has_run_political_ads) else NA,
            cats) |>
  mutate(categories = map_chr(cats, \(x) paste(x, collapse = " | ")),
         cat_drop   = map_lgl(cats, \(x) any(norm(x) %in% norm(DROP)) ||
                                         any(grepl(DROP_PATTERN, norm(x)))),
         cat_screen = map_lgl(cats, \(x) any(norm(x) %in% norm(SCREEN_CATS))),
         decision   = case_when(cat_drop | family %in% "drop" ~ "drop",
                                family %in% KEEP_FAMILIES & !cat_screen ~ "keep",
                                TRUE ~ "screen"),
         reason     = case_when(family %in% "drop" ~ "Wikidata: political/news/advocacy/state",
                                cat_drop ~ "MCL category: political/news/advocacy",
                                is.na(family) ~ "not matched to the ranking",
                                family == "screen" ~ "Wikidata: ambiguous (news, academia, public body, place)",
                                cat_screen ~ "MCL category: comedy/talk/interest",
                                TRUE ~ paste("Wikidata family:", family))) |>
  select(-cats) |>
  arrange(wiki_rank)
print(count(classified, decision, reason))
cat("Kept Pages that have run political or social-issue ads (flagged, not excluded):",
    sum(classified$decision == "keep" & coalesce(classified$political_ads, FALSE)), "\n")
write_csv(count(classified, decision, reason), file.path(OUT_DIR, "classification_counts.csv"))
write_csv(count(filter(classified, decision == "keep"), family),
          file.path(OUT_DIR, "keep_families.csv"))

# =============================================================================
# Step 4: sizing and the final list, free (estimate + budgets).
# Kept Pages are taken round-robin across families, highest 2020 pageviews
# first. Each is estimated per phase (4 calls) only when reached, and the walk
# stops at TARGET_ROWS, so no estimate is spent on Pages the budget cannot
# take. Pages estimating 0 posts in some phase are skipped (likely inactive).
# Estimates are coarse and not additive at small counts (mcl-api skill,
# verified 2026-10-14): they size the collection; the paper's activity filter
# is applied to the collected posts, as for the politicians.
# Set TARGET_ROWS in a cell to override (e.g. to plan while the budget is
# being spent on another country).
# =============================================================================
PHASE_WIN <- PHASES |>
  transmute(phase, start = as.POSIXct(paste(start, "00:00:00"), tz = "UTC"),
            end = as.POSIXct(paste(end, "23:59:59"), tz = "UTC"))
estimate_one <- function(pid, start, end) {
  e <- mcl_get("facebook/posts/estimate",
               list("surface_ids" = list(pid), "since" = epoch(start), "until" = epoch(end)))
  as.numeric(e$estimated_results %||% NA)
}

budget <- read_budget()
headroom <- budget$max_usage_limit - budget$total_usage
if (!exists("TARGET_ROWS")) TARGET_ROWS <- min(400000, 0.8 * headroom)  # 20% margin
cat("Budget limit", budget$max_usage_limit, "| used", budget$total_usage,
    "| target rows", TARGET_ROWS, "\n")

pool <- classified |>
  filter(decision == "keep") |>
  group_by(family) |> arrange(wiki_rank, .by_group = TRUE) |>
  mutate(turn = row_number()) |> ungroup() |>
  arrange(turn, wiki_rank)

est_file <- file.path(OUT_DIR, "estimates.rds")
est <- if (file.exists(est_file)) readRDS(est_file) else
  tibble(page_id = character(), phase = character(), est = numeric())
page_size <- function(pid) {
  e <- filter(est, page_id == pid)
  if (nrow(e) == 0) {
    e <- tibble(page_id = pid, phase = PHASE_WIN$phase,
                est = pmap_dbl(PHASE_WIN, \(phase, start, end) estimate_one(pid, start, end)))
    est <<- bind_rows(est, e)
  }
  list(rows = sum(e$est, na.rm = TRUE), zero_phase = any(e$est == 0, na.rm = TRUE))
}
sel <- character(); total <- 0; n_zero <- 0; n_est <- 0
for (k in seq_len(nrow(pool))) {
  sz <- page_size(pool$id[k]); n_est <- n_est + 1
  if (sz$zero_phase) { n_zero <- n_zero + 1; next }
  if (total + sz$rows > TARGET_ROWS) break
  sel <- c(sel, pool$id[k]); total <- total + sz$rows
  if (n_est %% 20 == 0) { saveRDS(est, est_file)
    cat("  estimated", n_est, "| selected", length(sel), "| rows", total, "\n"); flush.console() }
}
saveRDS(est, est_file)
final <- pool |> filter(id %in% sel) |>
  left_join(est |> group_by(page_id) |> summarise(rows = sum(est, na.rm = TRUE)),
            by = c("id" = "page_id"))
cat("Keep pool", nrow(pool), "| estimated", n_est, "| skipped (0 posts in a phase)", n_zero,
    "| final list:", nrow(final), "Pages,", total, "estimated rows\n")
print(count(final, family))
write_csv(count(final, family), file.path(OUT_DIR, "final_families.csv"))

# =============================================================================
# Step 5: audit, the only hand coding. AUDIT_N Pages drawn at random from the
# final list, each with its five most-viewed T0 posts (a surface_ids search,
# no keyword). Two coders mark each Page "ok" or "political" in audit.csv
# (inside the SRE). On rerun: the share flagged and Cohen's kappa are
# reported, and Pages both coders flag are removed from FINAL_IDS.
# =============================================================================
AUDIT_N <- 50L
T0_START <- as.POSIXct(paste(PHASES$start[1], "00:00:00"), tz = "UTC")
T0_END   <- as.POSIXct(paste(PHASES$end[1], "23:59:59"), tz = "UTC")
audit_file <- file.path(OUT_DIR, "audit.csv")
if (!file.exists(audit_file)) {
  set.seed(20261214)
  aud <- final |> slice_sample(n = min(AUDIT_N, nrow(final)))
  text_file <- file.path(OUT_DIR, "audit_posts.rds")
  audit_posts <- if (file.exists(text_file)) readRDS(text_file) else tibble(surface_id = character())
  todo <- setdiff(aud$id, audit_posts$surface_id)
  if (length(todo)) {
    new <- map(todo, \(pid) {
      d <- safe_get_data(mcl_get("facebook/posts/preview",
             list("surface_ids" = list(pid), "since" = epoch(T0_START), "until" = epoch(T0_END),
                  "sort" = "most_to_least_views", "fields" = "id,text,statistics{views}",
                  "limit" = 5L)))
      if (is.null(d)) tibble(surface_id = pid) else mutate(d, surface_id = pid)
    }) |> list_rbind()
    audit_posts <- bind_rows(audit_posts, new); saveRDS(audit_posts, text_file)
  }
  aud |> transmute(id, name, family, categories, wiki_rank, political_ads,
                   coder1 = NA_character_, coder2 = NA_character_) |>
    write_csv(audit_file, na = "")
  cat("\nWrote", audit_file, "-", nrow(aud), "Pages to audit (posts in audit_posts.rds).",
      "Mark coder1 and coder2 'ok' or 'political', then rerun.\n")
}

kappa2 <- function(a, b) {                        # Cohen's kappa, two coders
  lv <- union(unique(a), unique(b)); a <- factor(a, lv); b <- factor(b, lv)
  tab <- table(a, b); n <- sum(tab); po <- sum(diag(tab)) / n
  pe <- sum(rowSums(tab) * colSums(tab)) / n^2
  (po - pe) / (1 - pe)
}
audit <- read_csv(audit_file, col_types = cols(.default = col_character())) |>
  filter(!is.na(coder1), !is.na(coder2))
if (nrow(audit)) {
  cat("Audit:", nrow(audit), "Pages | flagged political by either coder",
      round(mean(audit$coder1 == "political" | audit$coder2 == "political"), 3),
      "| by both", round(mean(audit$coder1 == "political" & audit$coder2 == "political"), 3),
      "| agreement", round(mean(audit$coder1 == audit$coder2), 3),
      "| Cohen's kappa", round(kappa2(audit$coder1, audit$coder2), 3), "\n")
  flagged <- audit$id[audit$coder1 == "political" & audit$coder2 == "political"]
  final <- filter(final, !id %in% flagged)
} else cat("Audit not filled yet: FINAL_IDS below is before the audit.\n")

# Paste this into collect_v2.R (or a notebook cell, which survives the wipe):
cat("\nFINAL_IDS <- c(", paste0('"', final$id, '"', collapse = ",\n  "), ")\n")
