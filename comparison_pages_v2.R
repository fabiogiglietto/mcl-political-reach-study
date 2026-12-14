# =============================================================================
# Non-political comparison Pages, discovery (steps 0-7 of plan_v2.md)
# R3.9, "When Platforms Demote Politics", Media and Communication 13549
#
# Runs inside Meta's SRE (R kernel, reticulate, MCL API v6.0). Steps 0-6 call
# only sync `preview` endpoints; step 7 calls `estimate` and `budgets`. This
# script contains NO client$post() call, so it cannot submit an async job.
# Collection is in collect_v2.R.
#
# Set COUNTRY, then run top to bottom. Every step caches to OUT_DIR, so a
# rerun skips finished work. The SRE wipes OUT_DIR on the 1st of the month:
# step 1 and step 7 print their results as R code to paste into a notebook
# cell, which survives the wipe.
#
# API facts used here (Meta docs fetched 2026-12-14; see plan_v2.md, Sources):
#   - posts/preview: q optional; surface_types, surface_countries are lists;
#     lang is a string or array; since/until accept UNIX seconds, are UTC,
#     and are inclusive ("on or after" / "on or before"); default sort
#     most_to_least_views; at most 1,000 results per search.
#   - pages/preview: page_ids (max 250), categories (list), admin_countries
#     (list); sort most_to_least_follower_count by default.
#   - page_categories: "list of up to three categories"; element shape
#     (string or object) is NOT documented -> checked in step 0.
# =============================================================================

if (!exists("COUNTRY")) COUNTRY <- "IT"        # "IT" for the pilot, then "BR"
if (!exists("OUT_ROOT")) OUT_ROOT <- "comparison_pages"

library(jsonlite)
library(dplyr)
library(tidyr)
library(purrr)
library(readr)

LANG    <- c(IT = "it", BR = "pt")[[COUNTRY]]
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

POST_FIELDS <- "id,creation_time,content_type,surface{id,name,type},statistics{views,reaction_count,comment_count,share_count}"
PAGE_FIELDS <- "id,name,username,page_categories,follower_count,about,description,verification_status,creation_date"
PAGE_FIELDS_TRANSPARENCY <- paste0(PAGE_FIELDS, ",page_transparency{has_run_political_ads}")

post_params <- function(since, until, limit = 100L) {
  list("surface_types"     = list("page"),
       "surface_countries" = list(COUNTRY),
       "lang"              = LANG,
       "since"             = since,
       "until"             = until,
       "sort"              = "most_to_least_views",
       "fields"            = POST_FIELDS,
       "limit"             = limit)
}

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
# Step 0: smoke tests. Run once per country, read the printout, then go on.
# Each check settles a point the docs leave open (plan_v2.md, "What MCL allows").
# =============================================================================
smoke_file <- file.path(OUT_DIR, "smoke.rds")
if (!file.exists(smoke_file)) {
  smoke <- list()
  b0 <- read_budget()

  # 0a. A q-less search with only page/country/lang/date filters runs, returns
  #     surface.id, statistics.views and creation_time, and respects the window.
  w <- day_window(as.Date("2021-03-10"))
  r <- mcl_get("facebook/posts/preview", post_params(w[["since"]], w[["until"]], 5L))
  df <- safe_get_data(r)
  if (is.null(df)) stop("q-less country search returned nothing. Fall back to the ",
                        "category frame (step 3b) as the only frame; see plan_v2.md.")
  need <- c("id", "surface.id", "surface.type", "statistics.views", "creation_time")
  miss <- setdiff(need, names(df))
  if (length(miss)) stop("fields missing from posts/preview: ", paste(miss, collapse = ", "))
  ct <- parse_mcl_time(df$creation_time)
  smoke$creation_time_example <- df$creation_time[1]
  smoke$window_ok <- all(ct >= as.POSIXct(w[["since"]], origin = "1970-01-01", tz = "UTC") &
                         ct <= as.POSIXct(w[["until"]], origin = "1970-01-01", tz = "UTC"))
  smoke$surface_types_seen <- unique(df$surface.type)
  print(select(df, surface.name, surface.type, statistics.views, creation_time))

  # 0b. Does a preview cost budget? (Meta's rate-limiting page counts "data
  #     records retrieved" for Library + API and does not exempt previews.)
  b1 <- read_budget()
  smoke$preview_cost <- b1$total_usage - b0$total_usage

  # 0c. page_categories shape, and whether page_transparency{...} is served.
  pid <- unique(df$surface.id)[1:min(5, n_distinct(df$surface.id))]
  pg <- tryCatch(safe_get_data(mcl_get("facebook/pages/preview",
          list("page_ids" = as.list(pid), "fields" = PAGE_FIELDS_TRANSPARENCY, "limit" = 10L))),
          error = function(e) { cat("page_transparency request failed:", conditionMessage(e), "\n"); NULL })
  smoke$transparency_ok <- !is.null(pg) && "page_transparency.has_run_political_ads" %in% names(pg)
  if (is.null(pg)) pg <- safe_get_data(mcl_get("facebook/pages/preview",
          list("page_ids" = as.list(pid), "fields" = PAGE_FIELDS, "limit" = 10L)))
  cat("\npage_categories structure:\n"); str(pg$page_categories)
  pg <- normalise_categories(pg)
  smoke$category_example <- unlist(pg$cats)[1]

  # 0d. The `categories` filter: does it take the label exactly as
  #     page_categories returns it? Try the label, then an UPPER_SNAKE form.
  lab <- smoke$category_example
  try_cat <- function(v) tryCatch(nrow(safe_get_data(mcl_get("facebook/pages/preview",
      list("categories" = list(v), "admin_countries" = list(COUNTRY),
           "fields" = "id,name,page_categories,follower_count", "limit" = 5L)))) %||% 0L,
      error = function(e) -1L)
  smoke$category_filter <- c(label = try_cat(lab),
                             upper_snake = try_cat(toupper(gsub("[^A-Za-z0-9]+", "_", lab))))

  # 0e. Does an estimate cost budget?
  b2 <- read_budget()
  e <- mcl_get("facebook/posts/estimate", list("surface_ids" = as.list(pid[1]),
                 "since" = epoch(WINDOW_START), "until" = epoch(WINDOW_END)))
  smoke$estimate_example <- e$estimated_results
  Sys.sleep(5)
  smoke$estimate_cost <- read_budget()$total_usage - b2$total_usage

  saveRDS(smoke, smoke_file)
}
smoke <- readRDS(smoke_file)
cat("\n--- Smoke test ---\n"); str(smoke)
INCLUDE_TRANSPARENCY <- isTRUE(smoke$transparency_ok)
CATEGORY_FORM <- if ((smoke$category_filter[["label"]] %||% 0) > 0) "label" else
                 if ((smoke$category_filter[["upper_snake"]] %||% 0) > 0) "upper_snake" else NA
if (!isTRUE(smoke$window_ok))
  warning("posts outside the requested UTC window: step 2 filters on creation_time anyway")

# =============================================================================
# Step 1: 40 sample days, 5 per month, 3 Jan - 21 Aug 2021 (T0, before the T1
# detection range opens on 22 Aug). The list is printed as code for a notebook
# cell; the same days are used for IT and BR.
# =============================================================================
set.seed(20211)
window_days <- seq(as.Date("2021-01-03"), as.Date("2021-08-21"), by = "day")
sample_days <- tibble(day = window_days, month = format(window_days, "%m")) |>
  group_by(month) |> slice_sample(n = 5) |> ungroup() |> arrange(day) |> pull(day)
stopifnot(length(sample_days) == 40L)
cat("\nSAMPLE_DAYS <- as.Date(c(", paste0('"', sample_days, '"', collapse = ", "), "))\n")

# =============================================================================
# Step 2: the 1,000 most-viewed page posts per sample day (10 calls a day,
# ~7 minutes for 40 days). `views` are lifetime counts as of MCL's last
# refresh, not 2021 counts: see plan_v2.md, Selection.
# =============================================================================
MAX_PAGES <- 10L                                  # 10 x 100 = the 1,000 cap
pull_top_day <- function(d) {
  f <- file.path(OUT_DIR, paste0("top_", d, ".rds"))
  if (file.exists(f)) return(readRDS(f))
  w <- day_window(d)
  acc <- list(); after <- NULL; seen <- character()
  for (i in seq_len(MAX_PAGES)) {
    p  <- c(post_params(w[["since"]], w[["until"]]), if (!is.null(after)) list("after" = after))
    pg <- mcl_get("facebook/posts/preview", p)
    df <- safe_get_data(pg); if (is.null(df)) break
    acc[[i]] <- df
    after <- pg$paging$cursors$after
    if (is.null(after) || !nzchar(after) || after %in% seen) break
    seen <- c(seen, after)
  }
  out <- bind_rows(acc)
  if (nrow(out) == 0) { saveRDS(out, f); return(out) }
  out <- out |>
    mutate(rank = row_number(),                   # rank in MCL's view order
           ct = parse_mcl_time(creation_time),
           sample_day = d) |>
    filter(as.Date(ct, tz = "UTC") == d) |>      # client-side window check
    distinct(id, .keep_all = TRUE)
  saveRDS(out, f)
  cat(as.character(d), ":", nrow(out), "posts\n"); flush.console()
  out
}
top_posts <- map(sample_days, pull_top_day) |> list_rbind()

# =============================================================================
# Step 3: candidate pool. A page enters if it appears on >= 3 of 40 days.
# =============================================================================
MIN_DAYS <- 3L
pool <- top_posts |>
  filter(tolower(surface.type) == "page") |>
  group_by(page_id = surface.id) |>
  summarise(page_name    = first(surface.name),
            n_days       = n_distinct(sample_day),
            n_posts      = n(),
            median_views = median(statistics.views, na.rm = TRUE),
            best_rank    = min(rank),
            video_share  = mean(content_type %in% c("video", "reel", "videos"), na.rm = TRUE),
            .groups = "drop") |>
  arrange(desc(n_days), desc(median_views))
candidates <- filter(pool, n_days >= MIN_DAYS)
cat(nrow(pool), "pages in the pool;", nrow(candidates), "appear on >=", MIN_DAYS, "days\n")
write_csv(count(pool, n_days), file.path(OUT_DIR, "pool_n_days.csv"))   # aggregate only

# =============================================================================
# Step 4: page metadata and categories (batches of 100; the cap is 250).
# =============================================================================
fields_now <- if (INCLUDE_TRANSPARENCY) PAGE_FIELDS_TRANSPARENCY else PAGE_FIELDS
lookup_pages <- function(ids) {
  f <- file.path(OUT_DIR, "pages.rds")
  if (file.exists(f)) {
    have <- readRDS(f)
    if (all(ids %in% have$looked_up)) return(have$pages)
  }
  pages <- split(ids, ceiling(seq_along(ids) / 100)) |>
    map(\(b) safe_get_data(mcl_get("facebook/pages/preview",
          list("page_ids" = as.list(b), "fields" = fields_now, "limit" = 100L)))) |>
    compact() |> list_rbind()
  saveRDS(list(pages = pages, looked_up = ids), f)
  pages
}
pages <- lookup_pages(candidates$page_id) |> normalise_categories()
not_returned <- setdiff(candidates$page_id, pages$id)
cat(length(not_returned), "candidate pages not returned by pages/preview (deleted or",
    "no longer eligible); they are dropped and counted in the flow diagram\n")

category_values <- tibble(category = unlist(pages$cats)) |> count(category, sort = TRUE)
print(category_values, n = 200)
write_csv(category_values, file.path(OUT_DIR, "category_values.csv"))  # labels + counts only

# =============================================================================
# Step 5: classify by category.
#   drop   - any category on DROP, or matching DROP_PATTERN (catches labels
#            that the list misses or that come back localised)
#   keep   - every category on KEEP (and at least one category)
#   screen - everything else, pages with no category, and pages that have
#            run political or social-issue ads
# The lists are fixed after the Italian pilot and before Brazil.
# =============================================================================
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
  transmute(id, name, follower_count = as.numeric(follower_count),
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
  left_join(candidates, by = c("id" = "page_id")) |>
  arrange(decision, desc(n_days))
print(count(classified, decision, reason))
write_csv(count(classified, decision, reason), file.path(OUT_DIR, "classification_counts.csv"))

# =============================================================================
# Step 3b (cross-check, optional): the category frame. For each KEEP label,
# the 100 Pages with most followers today whose admins are in COUNTRY. Sorted
# by 2026 followers, so it is NOT used for selection: it measures how much the
# post frame misses (overlap reported in the paper's appendix).
# =============================================================================
RUN_CATEGORY_FRAME <- TRUE
if (RUN_CATEGORY_FRAME && !is.na(CATEGORY_FORM)) {
  f <- file.path(OUT_DIR, "category_frame.rds")
  if (!file.exists(f)) {
    to_form <- function(l) if (CATEGORY_FORM == "label") l else toupper(gsub("[^A-Za-z0-9]+", "_", l))
    frame2 <- map(KEEP, \(l) {
      d <- safe_get_data(mcl_get("facebook/pages/preview",
             list("categories" = list(to_form(l)), "admin_countries" = list(COUNTRY),
                  "fields" = "id,name,follower_count", "limit" = 100L)))
      if (!is.null(d)) mutate(select(d, any_of(c("id", "name", "follower_count"))), keep_label = l)
    }) |> compact() |> list_rbind()
    saveRDS(frame2, f)
  }
  frame2 <- readRDS(f)
  kept <- classified$id[classified$decision == "keep"]
  cat("Category frame:", n_distinct(frame2$id), "pages;",
      sum(kept %in% frame2$id), "of", length(kept), "kept post-frame pages are in it\n")
}

# =============================================================================
# Step 6: hand-screen material, inside the SRE only. Two coders read name,
# About, categories and the five most-viewed sampled posts of every keep and
# screen page, then fill coder1/coder2 with keep or drop.
# =============================================================================
to_screen <- filter(classified, decision != "drop")
screen_posts <- top_posts |>
  filter(surface.id %in% to_screen$id) |>
  group_by(surface.id) |> slice_max(statistics.views, n = 5, with_ties = FALSE) |>
  ungroup() |> select(surface.id, surface.name, id, statistics.views)

fetch_text <- function(post_ids) {                # post_ids: <= 250 per call
  split(post_ids, ceiling(seq_along(post_ids) / 250)) |>
    map(\(b) safe_get_data(mcl_get("facebook/posts/preview",
          list("post_ids" = as.list(b), "fields" = "id,text", "limit" = 100L)))) |>
    compact() |> list_rbind()
}
text_file <- file.path(OUT_DIR, "screen_text.rds")
if (!file.exists(text_file)) saveRDS(fetch_text(screen_posts$id), text_file)
screen_posts <- left_join(screen_posts,
                          distinct(select(readRDS(text_file), id, any_of("text")), id, .keep_all = TRUE),
                          by = "id")
saveRDS(list(classified = classified, screen_posts = screen_posts),
        file.path(OUT_DIR, "screen_material.rds"))

coding_file <- file.path(OUT_DIR, "coding.csv")
if (!file.exists(coding_file)) {
  to_screen |>
    transmute(id, name, categories, reason, follower_count, n_days,
              family = NA_character_, coder1 = NA_character_, coder2 = NA_character_) |>
    write_csv(coding_file, na = "")
  cat("\nWrote", coding_file, "-", nrow(to_screen), "pages. Fill family, coder1 and",
      "coder2 (keep/drop), then rerun from step 7.\n")
}

kappa2 <- function(a, b) {                        # Cohen's kappa, two coders
  lv <- union(unique(a), unique(b)); a <- factor(a, lv); b <- factor(b, lv)
  tab <- table(a, b); n <- sum(tab); po <- sum(diag(tab)) / n
  pe <- sum(rowSums(tab) * colSums(tab)) / n^2
  (po - pe) / (1 - pe)
}

# =============================================================================
# Step 7: sizing and the final list. Runs only once coding.csv is filled.
# Estimates are coarse and not additive at small counts (mcl-api skill,
# verified 2026-10-14), so they size the collection and pre-screen obviously
# dead pages; the paper's activity filter itself is applied to the collected
# posts, as for the politicians.
# =============================================================================
coding <- read_csv(coding_file, col_types = cols(.default = col_character()))
if (all(is.na(coding$coder1)) || all(is.na(coding$coder2))) {
  cat("\ncoding.csv not filled yet: stopping before step 7.\n")
} else {
  coded <- filter(coding, !is.na(coder1), !is.na(coder2))
  cat("Coded:", nrow(coded), "pages; agreement", round(mean(coded$coder1 == coded$coder2), 3),
      "; Cohen's kappa", round(kappa2(coded$coder1, coded$coder2), 3), "\n")
  final_pool <- filter(coded, coder1 == "keep", coder2 == "keep")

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
    left_join(select(final_pool, id, name, family, n_days), by = c("page_id" = "id"))
  cat(sum(sizing$zero_phase), "pages estimate 0 posts in some phase (likely inactive);",
      "they are kept out of the list\n")

  budget <- read_budget()
  headroom <- budget$max_usage_limit - budget$total_usage
  TARGET_ROWS <- min(400000, 0.8 * headroom)     # 20% margin: estimates can run high
  # Round-robin across families, most persistent pages first, up to the target.
  final <- sizing |>
    filter(!zero_phase) |>
    group_by(family) |> arrange(desc(n_days), .by_group = TRUE) |>
    mutate(turn = row_number()) |> ungroup() |>
    arrange(turn, desc(n_days)) |>
    mutate(cum_rows = cumsum(rows)) |>
    filter(cum_rows <= TARGET_ROWS)
  cat("Headroom", headroom, "| target", TARGET_ROWS, "| final list:", nrow(final),
      "pages,", sum(final$rows), "estimated rows\n")
  print(count(final, family))
  if (any(final$max_year > 90000)) cat("Some page-years exceed 90,000: collect_v2.R splits them\n")
  write_csv(count(final, family), file.path(OUT_DIR, "final_families.csv"))
  # Paste this into collect_v2.R (or a notebook cell, which survives the wipe):
  cat("\nFINAL_IDS <- c(", paste0('"', final$page_id, '"', collapse = ",\n  "), ")\n")
}
