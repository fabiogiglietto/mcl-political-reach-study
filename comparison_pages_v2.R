# =============================================================================
# Non-political comparison Pages, discovery (steps 1-5 of plan_v2.md)
# R3.9, "When Platforms Demote Politics", Media and Communication 13549
#
# Runs inside Meta's SRE (R kernel, reticulate, MCL API v6.0). It calls only
# sync `preview`, `estimate` and `budgets` endpoints, which cost no budget
# [verified 2026-12-14]. It contains NO client$post() call, so it cannot
# submit an async job. Collection is in collect_v2.R.
#
# The frame is built OUTSIDE the SRE by frame_wikidata.R (Wikidata items with
# a Facebook username, ranked by 2020 Wikipedia pageviews), imported in the
# Content Library UI as one producer list per country, and given an API list
# ID there. Before running, paste two things into a notebook cell (cells
# survive the monthly wipe; files do not):
#   LIST_ID        the API list ID, e.g. "2026-12-14-ghue"
#   RANK_USERNAMES the ranked usernames printed by frame_wikidata.R
#                  (data/frame/rank_{IT,BR}.R)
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

# Study window and phases: UTC, Sunday-to-Saturday weeks, as in the paper.
WINDOW_START <- as.POSIXct("2021-01-03 00:00:00", tz = "UTC")
WINDOW_END   <- as.POSIXct("2025-12-27 23:59:59", tz = "UTC")
PHASES <- tibble(
  phase = c("T0", "T1", "T2", "T3"),
  start = as.Date(c("2021-01-03", "2021-09-26", "2023-04-30", "2025-03-09")),
  end   = as.Date(c("2021-09-25", "2023-04-29", "2025-03-08", "2025-12-27"))
)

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
stopifnot("LIST_ID must be an API list ID (YYYY-MM-DD-xxxx)" =
            is.character(LIST_ID) && grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z-]+$", LIST_ID),
          "RANK_USERNAMES must be a character vector" =
            is.character(RANK_USERNAMES) && length(RANK_USERNAMES) > 0)
T0_START <- as.POSIXct(paste(PHASES$start[1], "00:00:00"), tz = "UTC")
T0_END   <- as.POSIXct(paste(PHASES$end[1], "23:59:59"), tz = "UTC")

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
# Step 3: rank by 2020 Wikipedia pageviews (the order of RANK_USERNAMES), then
# classify by category.
#   drop   - any category on DROP, or matching DROP_PATTERN (catches labels
#            that the list misses or that come back localised)
#   keep   - every category on KEEP (and at least one category)
#   screen - everything else, Pages with no category, and Pages that have
#            run political or social-issue ads
# Pages are matched to the ranking by username. A Page imported through an
# old-style or numeric URL may not match; it is ranked last and counted.
# =============================================================================
rank_tbl <- tibble(username = tolower(RANK_USERNAMES), wiki_rank = seq_along(RANK_USERNAMES)) |>
  distinct(username, .keep_all = TRUE)
pages <- pages |>
  mutate(username_l = tolower(if ("username" %in% names(pages)) username else NA_character_)) |>
  left_join(rank_tbl, by = c("username_l" = "username"))
cat(sum(is.na(pages$wiki_rank)), "of", nrow(pages), "Pages not matched to the ranking by",
    "username: ranked last\n")
pages$wiki_rank[is.na(pages$wiki_rank)] <- length(RANK_USERNAMES) + 1L

category_values <- tibble(category = unlist(pages$cats)) |> count(category, sort = TRUE)
print(category_values, n = 200)
write_csv(category_values, file.path(OUT_DIR, "category_values.csv"))  # labels + counts only

KEEP <- c("Movie", "Fictional Character", "Video Game", "Gaming Video Creator",
          "Athlete", "Sports Team", "Sports League", "Amateur Sports Team", "Sports",
          "Musician/Band", "Musician", "Artist", "Album", "Dancer",
          "Food & Beverage", "Kitchen/Cooking", "Restaurant", "Recipe", "Bakery",
          "Brand", "Product/Service", "Shopping & Retail", "Clothing (Brand)",
          "Beauty, Cosmetic & Personal Care", "Motor Vehicle Company", "App Page",
          "Pet", "Animal", "Travel Company", "Hotel", "Fashion Model", "Games/Toys")
# Moved from KEEP to the hand screen in v2: "TV Show" (includes political talk
# shows), "Comedian" (Brazilian humor pages are a known political channel),
# "Interest" (a catch-all).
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
                       "igreja|chiesa|relig|advoca|activis|ativis|attivis")
norm <- function(x) tolower(trimws(x))

classified <- pages |>
  transmute(id, name, wiki_rank, follower_count = as.numeric(follower_count),
            about = if ("about" %in% names(pages)) about else NA_character_,
            political_ads = if ("page_transparency.has_run_political_ads" %in% names(pages))
              as.logical(page_transparency.has_run_political_ads) else NA,
            cats) |>
  mutate(categories = map_chr(cats, \(x) paste(x, collapse = " | ")),
         n_cats     = lengths(cats),
         any_drop   = map_lgl(cats, \(x) any(norm(x) %in% norm(DROP)) ||
                                         any(grepl(DROP_PATTERN, norm(x)))),
         all_keep   = map_lgl(cats, \(x) length(x) > 0 && all(norm(x) %in% norm(KEEP))),
         decision   = case_when(any_drop ~ "drop",
                                all_keep & !coalesce(political_ads, FALSE) ~ "keep",
                                TRUE ~ "screen"),
         reason     = case_when(any_drop ~ "political/news/advocacy category",
                                n_cats == 0 ~ "no category",
                                coalesce(political_ads, FALSE) ~ "has run political or issue ads",
                                all_keep ~ "all categories non-political",
                                TRUE ~ "broad or unlisted category")) |>
  select(-cats) |>
  arrange(wiki_rank)
print(count(classified, decision, reason))
write_csv(count(classified, decision, reason), file.path(OUT_DIR, "classification_counts.csv"))

# =============================================================================
# Step 4: hand-screen material, inside the SRE only. The SCREEN_MAX
# highest-ranked keep and screen Pages, each with its five most-viewed T0
# posts (a surface_ids search, which needs no keyword). Two coders read name,
# About, categories and posts, then fill family, coder1 and coder2.
# =============================================================================
SCREEN_MAX <- 150L
to_screen <- classified |> filter(decision != "drop") |> slice_head(n = SCREEN_MAX)

text_file <- file.path(OUT_DIR, "screen_posts.rds")
screen_posts <- if (file.exists(text_file)) readRDS(text_file) else tibble(surface_id = character())
todo <- setdiff(to_screen$id, screen_posts$surface_id)
if (length(todo)) {
  new <- map(todo, \(pid) {
    d <- safe_get_data(mcl_get("facebook/posts/preview",
           list("surface_ids" = list(pid), "since" = epoch(T0_START), "until" = epoch(T0_END),
                "sort" = "most_to_least_views", "fields" = "id,text,statistics{views}",
                "limit" = 5L)))
    if (is.null(d)) tibble(surface_id = pid) else mutate(d, surface_id = pid)
  }) |> list_rbind()
  screen_posts <- bind_rows(screen_posts, new)
  saveRDS(screen_posts, text_file)
}
saveRDS(list(classified = classified, screen_posts = screen_posts),
        file.path(OUT_DIR, "screen_material.rds"))

coding_file <- file.path(OUT_DIR, "coding.csv")
if (!file.exists(coding_file)) {
  to_screen |>
    transmute(id, name, wiki_rank, categories, reason, follower_count,
              family = NA_character_, coder1 = NA_character_, coder2 = NA_character_) |>
    write_csv(coding_file, na = "")
  cat("\nWrote", coding_file, "-", nrow(to_screen), "Pages. Fill family, coder1 and",
      "coder2 (keep/drop), then rerun from step 5.\n")
}

kappa2 <- function(a, b) {                        # Cohen's kappa, two coders
  lv <- union(unique(a), unique(b)); a <- factor(a, lv); b <- factor(b, lv)
  tab <- table(a, b); n <- sum(tab); po <- sum(diag(tab)) / n
  pe <- sum(rowSums(tab) * colSums(tab)) / n^2
  (po - pe) / (1 - pe)
}

# =============================================================================
# Step 5: sizing and the final list. Runs only once coding.csv is filled.
# Estimates are coarse and not additive at small counts (mcl-api skill,
# verified 2026-10-14), so they size the collection and pre-screen obviously
# dead Pages; the paper's activity filter itself is applied to the collected
# posts, as for the politicians.
# =============================================================================
coding <- read_csv(coding_file, col_types = cols(.default = col_character()))
if (all(is.na(coding$coder1)) || all(is.na(coding$coder2))) {
  cat("\ncoding.csv not filled yet: stopping before step 5.\n")
} else {
  coded <- filter(coding, !is.na(coder1), !is.na(coder2))
  cat("Coded:", nrow(coded), "Pages; agreement", round(mean(coded$coder1 == coded$coder2), 3),
      "; Cohen's kappa", round(kappa2(coded$coder1, coded$coder2), 3), "\n")
  final_pool <- filter(coded, coder1 == "keep", coder2 == "keep") |>
    mutate(wiki_rank = as.integer(wiki_rank))

  YEARS <- tibble(year = 2021:2025) |>
    mutate(start = pmax(as.POSIXct(paste0(year, "-01-01"), tz = "UTC"), WINDOW_START),
           end   = pmin(as.POSIXct(paste0(year, "-12-31 23:59:59"), tz = "UTC"), WINDOW_END))
  PHASE_WIN <- PHASES |>
    transmute(phase, start = as.POSIXct(paste(start, "00:00:00"), tz = "UTC"),
              end = as.POSIXct(paste(end, "23:59:59"), tz = "UTC"))
  estimate_one <- function(pid, start, end) {
    e <- mcl_get("facebook/posts/estimate",
                 list("surface_ids" = list(pid), "since" = epoch(start), "until" = epoch(end)))
    tibble(est = as.numeric(e$estimated_results %||% NA),
           complete = isTRUE(e$expected_complete))
  }
  est_file <- file.path(OUT_DIR, "estimates.rds")
  est <- if (file.exists(est_file)) readRDS(est_file) else tibble(page_id = character())
  todo <- setdiff(final_pool$id, est$page_id)
  if (length(todo)) {
    new <- map(todo, \(pid) bind_rows(
      pmap(YEARS, \(year, start, end) mutate(estimate_one(pid, start, end), unit = paste0("Y", year))),
      pmap(PHASE_WIN, \(phase, start, end) mutate(estimate_one(pid, start, end), unit = phase))
    ) |> mutate(page_id = pid)) |> list_rbind()
    est <- bind_rows(est, new); saveRDS(est, est_file)
  }

  sizing <- est |>
    group_by(page_id) |>
    summarise(rows = sum(est[startsWith(unit, "Y")], na.rm = TRUE),
              max_year = max(est[startsWith(unit, "Y")], na.rm = TRUE),
              zero_phase = any(est[unit %in% PHASES$phase] == 0, na.rm = TRUE),
              .groups = "drop") |>
    left_join(select(final_pool, id, name, family, wiki_rank), by = c("page_id" = "id"))
  cat(sum(sizing$zero_phase), "Pages estimate 0 posts in some phase (likely inactive);",
      "they are kept out of the list\n")

  budget <- read_budget()
  headroom <- budget$max_usage_limit - budget$total_usage
  TARGET_ROWS <- min(400000, 0.8 * headroom)     # 20% margin: estimates can run high
  # Round-robin across families, highest 2020 pageviews first, up to the target.
  final <- sizing |>
    filter(!zero_phase) |>
    group_by(family) |> arrange(wiki_rank, .by_group = TRUE) |>
    mutate(turn = row_number()) |> ungroup() |>
    arrange(turn, wiki_rank) |>
    mutate(cum_rows = cumsum(rows)) |>
    filter(cum_rows <= TARGET_ROWS)
  cat("Headroom", headroom, "| target", TARGET_ROWS, "| final list:", nrow(final),
      "Pages,", sum(final$rows), "estimated rows\n")
  print(count(final, family))
  if (any(final$max_year > 90000)) cat("Some Page-years exceed 90,000: collect_v2.R splits them\n")
  write_csv(count(final, family), file.path(OUT_DIR, "final_families.csv"))
  # Paste this into collect_v2.R (or a notebook cell, which survives the wipe):
  cat("\nFINAL_IDS <- c(", paste0('"', final$page_id, '"', collapse = ",\n  "), ")\n")
}
