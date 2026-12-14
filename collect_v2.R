# =============================================================================
# Non-political comparison Pages, collection (step 6 of plan_v2.md)
# R3.9, "When Platforms Demote Politics", Media and Communication 13549 (BR),
# and the Italian MPs paper (IT)
#
# Runs inside Meta's SRE (R kernel, reticulate, MCL API v6.0). SPENDS QUERY
# BUDGET. Read the whole file before running it.
#
#   A. Free positive control: a preview with the paper's exact `fields`
#      string; stops unless statistics.views, surface.id and creation_time
#      come back.
#   B. Free estimates per page x year; a page-year over 90,000 is split into
#      quarters.
#   C. Budget check against max_usage_limit read from `budgets`.
#   D. Guarded SNAPSHOT submissions, one per page x year, at most 1 a minute.
#      A ledger written right after each submission makes a rerun a no-op.
#      (Deleting a job does not refund its budget.)
#   E. Wait, download in the SAME calendar month (no job survives the
#      monthly wipe), and assert the required fields on the first file.
#   F. Combine, keep the study window, de-duplicate, build the weekly series
#      exactly as the paper does (UTC date, Sunday weeks, same imputation).
#
# Post-level data never leaves the SRE. Only the aggregates written in step F
# (weekly means by group) are candidates for export, as images or code.
# =============================================================================

if (!exists("COUNTRY")) COUNTRY <- "BR"
if (!exists("OUT_ROOT")) OUT_ROOT <- "comparison_pages"

# Paste the list printed by comparison_pages_v2.R (end of step 5). IDs are character.
if (!exists("FINAL_IDS")) FINAL_IDS <- c(
  # "1234567890123456",
)
stopifnot("FINAL_IDS must be a non-empty character vector of MCL IDs" =
            is.character(FINAL_IDS) && length(FINAL_IDS) > 0 && all(grepl("^[0-9]{6,}$", FINAL_IDS)))
FINAL_IDS <- unique(FINAL_IDS)

library(jsonlite)
library(dplyr)
library(purrr)
library(readr)

OUT_DIR <- file.path(OUT_ROOT, COUNTRY, "collection")
dir.create(file.path(OUT_DIR, "jobs"), recursive = TRUE, showWarnings = FALSE)

if (!exists("client")) {
  library(reticulate)
  client <- import("metacontentlibraryapi")$MetaContentLibraryAPIClient
}
client$set_default_version("6.0")

# The paper's field list (notebooks/00_data_download.ipynb), so the comparison
# posts carry the same columns as the politicians' posts.
FIELDS <- "id,creation_time,text,statistics,content_type,surface,post_owner,is_verified,is_branded_content"
REQUIRED <- c("statistics.views", "surface.id", "creation_time")

# Study window per country, as in comparison_pages_v2.R (complete Sunday weeks).
WINDOW <- list(BR = c("2021-01-03", "2025-12-27"), IT = c("2021-01-03", "2025-11-29"))
stopifnot("COUNTRY must be IT or BR" = COUNTRY %in% names(WINDOW))
WINDOW_START <- as.POSIXct(paste(WINDOW[[COUNTRY]][1], "00:00:00"), tz = "UTC")
WINDOW_END   <- as.POSIXct(paste(WINDOW[[COUNTRY]][2], "23:59:59"), tz = "UTC")
SPLIT_ABOVE  <- 90000          # page-years above this are split into quarters
MAX_SNAPSHOTS <- 90            # the cap is 100 concurrent SNAPSHOT jobs per user
FREE_SLOTS_BY_DELETING <- TRUE # delete OUR jobs once downloaded, only when slots run out
BUDGET_MARGIN <- 1.2           # estimates can run ~20% high; rows are reserved at submit
LABEL <- format(Sys.Date(), "%Y%m%d")

# --- Helpers (same as comparison_pages_v2.R; mcl-api skill) -------------------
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
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
.last_call <- Sys.time() - 10
mcl_get <- function(path, params = NULL) {
  wait <- 1.05 - as.numeric(difftime(Sys.time(), .last_call, units = "secs"))
  if (wait > 0) Sys.sleep(wait)
  .last_call <<- Sys.time()
  res <- if (is.null(params)) client$get(path = path) else client$get(path = path, params = params)
  mcl_fromJSON(res$text)
}
mcl_job_status <- function(job) toupper(trimws(job$get_status()))
mcl_wait_for_job <- function(job, poll = 30, timeout = 6 * 3600) {
  deadline <- Sys.time() + timeout
  repeat {
    st <- mcl_job_status(job)
    if (st == "COMPLETE") return(st)
    if (st %in% c("FAILED", "EXPIRED")) stop("Job ", st)
    if (Sys.time() > deadline) stop("Job not finished after ", timeout, " s (", st, ")")
    cat("  status:", st, "\n"); flush.console()
    Sys.sleep(poll)
  }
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
assert_fields <- function(df, what) {
  miss <- setdiff(REQUIRED, names(df))
  if (length(miss)) stop("Missing ", paste(miss, collapse = ", "), " in ", what,
                         ": the estimand depends on them. Nothing more is submitted.", call. = FALSE)
  invisible(TRUE)
}
headroom <- function() {
  b <- mcl_get("budgets")$queries
  as.numeric(b$max_usage_limit) - as.numeric(b$total_usage)
}

# =============================================================================
# A. Free positive control with the paper's exact fields string
# =============================================================================
pc <- mcl_get("facebook/posts/preview",
              list("surface_ids" = list(FINAL_IDS[1]),
                   "since" = as.integer(WINDOW_START),
                   "until" = as.integer(as.POSIXct("2021-12-31 23:59:59", tz = "UTC")),
                   "fields" = FIELDS, "limit" = 5L))
if (!is.data.frame(pc$data) || nrow(pc$data) == 0) stop("positive control returned no rows")
assert_fields(pc$data, "the preview with the paper's fields")
cat("Positive control OK:", paste(REQUIRED, collapse = ", "), "present\n")

# =============================================================================
# B. Chunks: page x year, page-years above SPLIT_ABOVE split into quarters
# =============================================================================
make_windows <- function(starts, ends) tibble(
  start = pmax(as.POSIXct(starts, tz = "UTC"), WINDOW_START),
  end   = pmin(as.POSIXct(ends, tz = "UTC"), WINDOW_END))
YEARS <- make_windows(paste0(2021:2025, "-01-01 00:00:00"), paste0(2021:2025, "-12-31 23:59:59")) |>
  mutate(unit = paste0("Y", 2021:2025))
quarters_of <- function(y) {
  q <- c("01-01", "04-01", "07-01", "10-01")
  qe <- c("03-31", "06-30", "09-30", "12-31")
  make_windows(paste0(y, "-", q, " 00:00:00"), paste0(y, "-", qe, " 23:59:59")) |>
    mutate(unit = paste0("Y", y, "Q", 1:4))
}
estimate_chunk <- function(pid, start, end) {
  e <- mcl_get("facebook/posts/estimate", list("surface_ids" = list(pid),
                 "since" = as.integer(start), "until" = as.integer(end)))
  tibble(est = as.numeric(e$estimated_results %||% NA), complete = isTRUE(e$expected_complete))
}

chunks_file <- file.path(OUT_DIR, "chunks.rds")
if (file.exists(chunks_file)) {
  chunks <- readRDS(chunks_file)
  stopifnot("FINAL_IDS changed since chunks.rds was written" =
              setequal(unique(chunks$page_id), FINAL_IDS))
} else {
  chunks <- map(FINAL_IDS, \(pid) {
    yr <- YEARS |> mutate(page_id = pid, est_tbl = map2(start, end, \(s, e) estimate_chunk(pid, s, e))) |>
      tidyr::unnest(est_tbl)
    big <- filter(yr, est > SPLIT_ABOVE | !complete)
    if (nrow(big)) {
      q <- map(as.integer(substr(big$unit, 2, 5)), quarters_of) |> list_rbind() |>
        mutate(page_id = pid, est_tbl = map2(start, end, \(s, e) estimate_chunk(pid, s, e))) |>
        tidyr::unnest(est_tbl)
      if (any(q$est > 100000 | !q$complete)) stop("page ", pid, ": a quarter still exceeds the cap")
      yr <- bind_rows(filter(yr, !unit %in% big$unit), q)
    }
    yr
  }) |> list_rbind() |>
    mutate(key = paste(COUNTRY, page_id, unit, sep = "_")) |>
    arrange(page_id, start)
  saveRDS(chunks, chunks_file)
}
cat(nrow(chunks), "chunks;", sum(chunks$est), "estimated rows\n")

# =============================================================================
# C. Budget check
# =============================================================================
ledger_file <- file.path(OUT_DIR, "jobs_ledger.csv")
read_ledger <- function() if (file.exists(ledger_file))
  read_csv(ledger_file, col_types = cols(.default = col_character())) else
  tibble(key = character(), job_id = character(), query_id = character(),
         submitted = character(), month = character(), file = character(),
         n_rows = character(), deleted = character())
write_ledger <- function(l) write_csv(l, ledger_file, na = "")

ledger <- read_ledger()
pending <- filter(chunks, !key %in% ledger$key)
need <- BUDGET_MARGIN * sum(pending$est)
room <- headroom()
cat("To submit:", nrow(pending), "chunks | need ~", round(need), "| headroom", room, "\n")
if (need > room) stop("Not enough budget for all chunks (need ", round(need), ", have ", room,
                      "). Shorten FINAL_IDS or ask Meta to raise max_usage_limit.")

# =============================================================================
# D + E. Guarded submissions, then downloads in the same month
# =============================================================================
active_snapshots <- function() {
  jl <- tryCatch(mcl_get("async/jobs")$jobs, error = function(e) NULL)
  if (!is.data.frame(jl)) {               # listing unavailable: count our own
    l <- read_ledger()
    return(sum(is.na(l$deleted) | !nzchar(l$deleted)))
  }
  sum(toupper(jl$mode) == "SNAPSHOT" & !toupper(jl$status) %in% c("EXPIRED", "FAILED", "DELETED"))
}
already_submitted_by_name <- function(name) {   # second guard; async/queries can 502
  txt <- tryCatch(client$get(path = "async/queries")$text, error = function(e) "")
  grepl(name, txt, fixed = TRUE)
}
.first_file_checked <- FALSE
download_job <- function(i) {
  l <- read_ledger(); row <- l[i, ]
  if (!is.na(row$file) && nzchar(row$file)) return(invisible())
  if (row$month != format(Sys.Date(), "%Y-%m"))
    stop("Job ", row$job_id, " was submitted in ", row$month,
         ": it did not survive the monthly wipe. Resubmit that chunk (costs budget again).")
  job <- client$get_async_job(job_id = row$job_id)
  mcl_wait_for_job(job)
  fn <- paste0(row$key, ".json")
  job$write_data_to_file(directory = file.path(OUT_DIR, "jobs"), filename = fn)
  d <- mcl_fromJSON(file.path(OUT_DIR, "jobs", fn))
  if (!is.data.frame(d)) d <- d$data %||% data.frame()
  if (nrow(d) > 0 && !.first_file_checked) {
    assert_fields(d, paste("job file", fn))
    .first_file_checked <<- TRUE
  }
  l$file[i] <- fn; l$n_rows[i] <- as.character(nrow(d))
  write_ledger(l)
  cat("  downloaded", row$key, ":", nrow(d), "rows\n"); flush.console()
}
free_one_slot <- function() {
  l <- read_ledger()
  i <- which(!is.na(l$file) & nzchar(l$file) & (is.na(l$deleted) | !nzchar(l$deleted)))[1]
  if (is.na(i)) {                      # nothing downloaded yet: download the oldest
    i <- which(is.na(l$file) | !nzchar(l$file))[1]
    download_job(i); l <- read_ledger()
  }
  client$delete(path = paste0("async/jobs/", l$job_id[i]))   # our job, data already on disk
  l$deleted[i] <- format(Sys.time(), tz = "UTC"); write_ledger(l)
}

for (k in seq_len(nrow(pending))) {
  ch <- pending[k, ]
  if (ch$key %in% read_ledger()$key) next                      # guard 1: ledger
  name <- paste("R3.9 comparison", ch$key, LABEL)
  if (already_submitted_by_name(paste("R3.9 comparison", ch$key)))  # guard 2: query names
    stop("A query named like '", name, "' already exists: add it to the ledger by hand, do not resubmit")
  while (active_snapshots() >= MAX_SNAPSHOTS) {
    if (!FREE_SLOTS_BY_DELETING) stop("Snapshot slots exhausted (", MAX_SNAPSHOTS, ")")
    free_one_slot()
  }
  if (headroom() < BUDGET_MARGIN * ch$est) stop("Budget headroom too low for ", ch$key)

  res <- mcl_fromJSON(client$post(path = "facebook/posts/job", params = list(
    "surface_ids" = list(ch$page_id),
    "since" = as.integer(ch$start), "until" = as.integer(ch$end),
    "fields" = FIELDS,
    "mode" = "SNAPSHOT",
    "name" = name,
    "description" = paste("Non-political comparison Page for R3.9, MCL v6.0,",
                          format(ch$start, "%Y-%m-%d"), "to", format(ch$end, "%Y-%m-%d"))))$text)
  write_ledger(bind_rows(read_ledger(), tibble(               # written before anything else
    key = ch$key, job_id = as.character(res$id), query_id = as.character(res$query_id %||% NA),
    submitted = format(Sys.time(), tz = "UTC"), month = format(Sys.Date(), "%Y-%m"),
    file = NA_character_, n_rows = NA_character_, deleted = NA_character_)))
  cat(sprintf('JOB "%s" "%s"\n', ch$key, res$id)); flush.console()   # echo into a markdown cell
  if (k < nrow(pending)) Sys.sleep(61)                         # async: 1 query a minute
}

l <- read_ledger()
for (i in which(is.na(l$file) | !nzchar(l$file))) download_job(i)

# =============================================================================
# F. Combine, window, de-duplicate; weekly series as in the paper
# =============================================================================
l <- read_ledger()
stopifnot("some chunks are not downloaded" = all(nzchar(l$file) & !is.na(l$file)),
          "some chunks were never submitted" = all(chunks$key %in% l$key))
posts <- map(file.path(OUT_DIR, "jobs", l$file), \(f) {
  d <- mcl_fromJSON(f); if (!is.data.frame(d)) d <- d$data %||% data.frame()
  if (nrow(d)) d else NULL
}) |> compact() |> list_rbind()
assert_fields(posts, "the combined posts")
n_raw <- nrow(posts)
posts <- posts |>
  mutate(ct = parse_mcl_time(creation_time)) |>
  filter(ct >= WINDOW_START, ct <= WINDOW_END) |>
  distinct(id, .keep_all = TRUE)
stopifnot("posts from pages outside FINAL_IDS" = all(posts$surface.id %in% FINAL_IDS))
cat("Rows:", n_raw, "downloaded,", nrow(posts), "after window and de-duplication\n")
saveRDS(posts, file.path(OUT_DIR, paste0("comparison_posts_", COUNTRY, ".rds")))  # stays in the SRE

# Same date and week definitions as notebooks 01-02: UTC date, Sunday weeks
# (lubridate::floor_date(date, "week") with the default week_start = 7).
posts <- posts |>
  mutate(date = as.Date(ct, tz = "UTC"),
         week = date - as.integer(format(date, "%w")),
         main_list = "Comparison",
         is_video = if ("content_type" %in% names(posts))
           grepl("video|reel", tolower(content_type)) else NA)

# The paper's activity filter, applied to collected posts: posts in every phase.
phase_of <- function(d) cut(d, breaks = as.Date(c("2021-01-03", "2021-09-26", "2023-04-30",
                                                  "2025-03-09", "2025-12-28")),
                            labels = c("T0", "T1", "T2", "T3"), right = FALSE)
active <- posts |> mutate(phase = phase_of(date)) |>
  group_by(surface.id) |> summarise(n_phases = n_distinct(phase), .groups = "drop")
cat(sum(active$n_phases < 4), "of", nrow(active), "pages fail the activity filter\n")

# Same imputation as the paper for views withheld below 100 (scripts/utils.R).
if (file.exists("scripts/utils.R")) {
  # Take only the two imputation functions: utils.R also loads packages that
  # the SRE may not have.
  ex <- parse("scripts/utils.R")
  want <- vapply(ex, \(e) is.call(e) && identical(e[[1]], as.name("<-")) &&
                   as.character(e[[2]])[1] %in% c("calculate_imputation_params", "impute_views"), TRUE)
  for (e in ex[want]) eval(e, envir = globalenv())
  imp <- calculate_imputation_params(posts, group_col = "main_list")
  posts$views_imp <- impute_views(posts$statistics.views, posts$main_list, imp)
} else {
  warning("scripts/utils.R not found: views_imp = statistics.views (no imputation)")
  posts$views_imp <- posts$statistics.views
}

weekly <- posts |>
  mutate(active_all = surface.id %in% active$surface.id[active$n_phases == 4]) |>
  group_by(week, active_all) |>
  summarise(n_posts = n(), n_pages = n_distinct(surface.id),
            avg_views = mean(views_imp, na.rm = TRUE),
            video_share = mean(is_video),
            .groups = "drop")
page_weekly <- posts |>                         # input to the account-level estimand
  group_by(surface.id, week) |>
  summarise(n_posts = n(), avg_views = mean(views_imp, na.rm = TRUE), .groups = "drop")
saveRDS(list(weekly = weekly, page_weekly = page_weekly, activity = active),
        file.path(OUT_DIR, paste0("comparison_weekly_", COUNTRY, ".rds")))
cat("Weeks:", n_distinct(weekly$week), "(expect 260)\n")
