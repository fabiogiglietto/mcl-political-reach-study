# =============================================================================
# Offline mock of the MCL client, for testing the pure-R parts of
# comparison_pages_v2.R and collect_v2.R outside the SRE.
#
# It imitates the *shape* of MCL responses as documented (Meta data dictionary
# and Facebook posts/Pages guides, fetched 2026-12-14) and as recorded in the
# mcl-api skill: `data` + `paging.cursors.after` on previews, unquoted numeric
# IDs on both sides of 2^53 (the hazard mcl_quote_ids() exists for),
# `estimated_results` / `expected_complete` on estimates, `queries.*` on
# budgets, `$jobs` on async/jobs, and a job object with get_status() and
# write_data_to_file(), and `lists/producers/{id}` with a `producers` table.
# The keyword rule observed live on 2026-12-14 is imitated: posts/preview
# without q, link, post_ids or surface_ids, and pages/preview without q or
# page_ids, fail with subcode 3790086. Nothing here is evidence about MCL's behaviour: it only
# exercises our code paths. Values are invented.
#
# Options (set before sourcing):
#   MOCK_CAT_SHAPE  "strings" (default) or "objects"  -- page_categories shape
#   MOCK_SEED       integer
# =============================================================================

if (!exists("MOCK_CAT_SHAPE")) MOCK_CAT_SHAPE <- "strings"
if (!exists("MOCK_SEED"))      MOCK_SEED      <- 1L

mock <- new.env()
mock$log <- character()
mock$jobs <- list()          # job_id -> list(params, status, mode, created)
mock$queries <- character()  # submitted query names
mock$usage <- 0L

local({
  set.seed(MOCK_SEED)
  n_pages <- 80L
  # Half the page IDs below 2^53 (16 digits), half above (17 digits): the mix
  # that makes jsonlite's bigint_as_char mangle the small ones.
  small <- paste0("10000000", sprintf("%08d", seq_len(n_pages / 2)))
  big   <- paste0("900719925474", sprintf("%05d", seq_len(n_pages / 2)))
  ids   <- c(small, big)
  cats <- list(
    c("Sports Team"), c("Musician/Band"), c("TV Show", "Comedian"), c("Politician"),
    c("Media/News Company"), c("Public Figure"), c("Kitchen/Cooking", "Recipe"),
    c("Brand", "Product/Service"), character(0), c("Digital Creator", "Video Creator"),
    c("Athlete"), c("Interest")
  )
  mock$pages <- data.frame(
    id = ids,
    name = paste("Mock page", seq_len(n_pages)),
    weight = rexp(n_pages),
    stringsAsFactors = FALSE
  )
  mock$pages$cats <- rep(cats, length.out = n_pages)
  mock$pages$political_ads <- seq_len(n_pages) %% 17 == 0
  mock$pages$posts_per_day <- round(runif(n_pages, 0.5, 12), 1)
  mock$pages$dead_after <- ifelse(seq_len(n_pages) %% 9 == 0, 2022, 9999)  # some pages stop
  # usernames; a few Pages have none (imported by numeric URL in real lists)
  mock$pages$username <- ifelse(seq_len(n_pages) %% 13 == 0, NA, paste0("MockPage", seq_len(n_pages)))
  mock$profiles <- data.frame(id = paste0("10000900", sprintf("%08d", 1:3)),
                              name = paste("Mock profile", 1:3), stringsAsFactors = FALSE)
})

missing_required <- function(params) stop(
  '{"title":"Missing required parameters","error_subcode":3790086,"status":400}', call. = FALSE)

# lists/producers/{id}: ids written unquoted, as the ID hazard allows.
mock_producer_list <- function(list_id) {
  recs <- c(sprintf('{"id":%s,"name":%s,"type":"page"}', mock$pages$id,
                    vapply(mock$pages$name, json_str, "")),
            sprintf('{"id":%s,"name":%s,"type":"profile"}', mock$profiles$id,
                    vapply(mock$profiles$name, json_str, "")))
  sprintf('{"id":"%s","name":"Mock list","platform":"facebook","producers":[%s]}',
          list_id, paste(recs, collapse = ","))
}

json_str <- function(x) jsonlite::toJSON(x, auto_unbox = TRUE)

# One post record, written by hand so IDs stay UNQUOTED (as MCL may send them).
mock_post_json <- function(post_id, page_row, t, views, fields_has_text = FALSE) {
  v <- if (is.na(views)) "" else sprintf('"views":%d,', as.integer(views))
  sprintf(paste0('{"id":%s,"creation_time":"%s","content_type":"%s",%s',
                 '"surface":{"id":%s,"name":%s,"type":"page"},',
                 '"statistics":{%s"reaction_count":%d,"comment_count":%d,"share_count":%d}}'),
          post_id, format(t, "%Y-%m-%dT%H:%M:%S", tz = "UTC"),
          sample(c("photo", "video", "link"), 1),
          if (fields_has_text) '"text":"mock text",' else "",
          page_row$id, json_str(page_row$name), v,
          sample(0:500, 1), sample(0:50, 1), sample(0:20, 1))
}

mock_page_json <- function(p) {
  cats <- p$cats[[1]]
  cat_json <- if (MOCK_CAT_SHAPE == "objects") {
    paste0("[", paste(sprintf('{"id":"%d","name":%s}', seq_along(cats), vapply(cats, json_str, "")),
                      collapse = ","), "]")
  } else json_str(I(cats))
  about <- if (as.integer(substr(p$id, 16, 16)) %% 3 == 0) "" else
    sprintf(',"about":%s', json_str(paste("About", p$name)))
  user <- if (is.na(p$username)) "" else sprintf(',"username":%s', json_str(p$username))
  sprintf(paste0('{"id":%s,"name":%s%s,"page_categories":%s,"follower_count":%d%s,',
                 '"verification_status":"not_verified",',
                 '"page_transparency":{"has_run_political_ads":%s}}'),
          p$id, json_str(p$name), user, cat_json, as.integer(p$weight * 1e6), about,
          tolower(as.character(p$political_ads)))
}

param_epoch <- function(x, end = FALSE) {
  if (is.null(x)) return(NULL)
  if (is.numeric(x)) return(as.numeric(x))
  t <- as.numeric(as.POSIXct(paste(x, "00:00:00"), tz = "UTC"))
  if (end) t + 3600 else t   # imitate the observed "sliver" of the until-day
}

mock_posts_preview <- function(params) {
  if (!any(c("q", "link", "post_ids", "surface_ids") %in% names(params))) missing_required()
  since <- param_epoch(params$since) %||% 0
  until <- param_epoch(params$until, end = TRUE) %||% (since + 86399)
  limit <- params$limit %||% 10L
  stopifnot("limit must be integer" = is.integer(limit))
  page_no <- if (is.null(params$after)) 1L else as.integer(sub("cursor", "", params$after))
  has_text <- grepl("text", params$fields %||% "")
  sel <- mock$pages
  if (!is.null(params$surface_ids)) sel <- sel[sel$id %in% unlist(params$surface_ids), ]
  if (!is.null(params$post_ids)) {
    ids <- unlist(params$post_ids)
    recs <- vapply(ids, function(pid) mock_post_json(pid, sel[1, ], as.POSIXct(since, tz = "UTC"),
                                                     500, TRUE), "")
    return(sprintf('{"data":[%s]}', paste(recs, collapse = ",")))
  }
  total <- if (is.null(params$surface_ids)) 1000L else min(1000L, 40L)
  n <- max(0L, min(limit, total - (page_no - 1L) * limit))
  if (n == 0L) return('{"data":[]}')
  set.seed(page_no + as.integer(since %% 1e5))
  rows <- sample(nrow(sel), n, replace = TRUE, prob = sel$weight)
  ts <- as.POSIXct(runif(n, since, until), origin = "1970-01-01", tz = "UTC")
  views <- sort(round(rexp(n) * 1e5) + 101, decreasing = TRUE)
  post_ids <- paste0("2", sprintf("%015d", sample(1e9, n)))
  recs <- vapply(seq_len(n), function(i)
    mock_post_json(post_ids[i], sel[rows[i], ], ts[i], views[i], has_text), "")
  more <- page_no * limit < total
  paging <- if (more) sprintf(',"paging":{"cursors":{"after":"cursor%d"}}', page_no + 1L) else ""
  sprintf('{"data":[%s]%s}', paste(recs, collapse = ","), paging)
}

mock_pages_preview <- function(params) {
  if (!any(c("q", "page_ids") %in% names(params))) missing_required()
  if (!is.null(params$page_ids)) {
    ids <- unlist(params$page_ids)
    stopifnot("page_ids max 250" = length(ids) <= 250)
    sel <- mock$pages[mock$pages$id %in% ids, ]
    sel <- sel[-1, ]  # imitate one looked-up page that MCL no longer returns
  } else {
    cat_q <- unlist(params$categories)
    sel <- mock$pages[vapply(mock$pages$cats, function(c) any(c %in% cat_q), TRUE), ]
    sel <- sel[order(-sel$weight), ]
  }
  if (nrow(sel) == 0) return('{"data":[]}')
  recs <- vapply(seq_len(nrow(sel)), function(i) mock_page_json(sel[i, ]), "")
  sprintf('{"data":[%s]}', paste(recs, collapse = ","))
}

mock_estimate <- function(params) {
  ids <- unlist(params$surface_ids)
  s <- param_epoch(params$since); u <- param_epoch(params$until, end = TRUE)
  p <- mock$pages[mock$pages$id %in% ids, ]
  yr <- as.integer(format(as.POSIXct(s, origin = "1970-01-01", tz = "UTC"), "%Y"))
  rate <- ifelse(yr >= p$dead_after, 0, p$posts_per_day)
  est <- round(sum(rate) * (u - s) / 86400 / 10) * 10   # coarse, like MCL's
  json_str(list(estimated_results = est, expected_complete = est < 100000))
}

mock_jobs_listing <- function() {
  if (length(mock$jobs) == 0) return('{"jobs":[]}')
  recs <- vapply(names(mock$jobs), function(j)
    sprintf('{"id":"%s","creation_time":%d,"update_time":%d,"status":"%s","mode":"%s","query_id":"q-%s"}',
            j, 1765000000L, 1765000000L, mock$jobs[[j]]$status, mock$jobs[[j]]$mode, j), "")
  sprintf('{"jobs":[%s]}', paste(recs, collapse = ","))
}

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

client <- list(
  set_default_version = function(v) invisible(NULL),
  get = function(path, params = NULL) {
    mock$log <- c(mock$log, paste("GET", path))
    if (startsWith(path, "lists/producers/")) return(list(text = mock_producer_list(sub(".*/", "", path))))
    txt <- switch(path,
      "facebook/posts/preview"    = mock_posts_preview(params),
      "facebook/pages/preview"    = mock_pages_preview(params),
      "facebook/posts/estimate"   = mock_estimate(params),
      "budgets"                   = sprintf('{"timestamp":"x","queries":{"current_usage":%d,"preallocated_rows_for_running_queries":0,"total_usage":%d,"max_usage_limit":500000}}',
                                            mock$usage, mock$usage),
      "async/jobs"                = mock_jobs_listing(),
      "async/queries"             = json_str(list(data = lapply(mock$queries, function(n) list(name = n)))),
      stop("mock: unknown GET path ", path))
    list(text = txt)
  },
  post = function(path, params = NULL, body = NULL) {
    mock$log <- c(mock$log, paste("POST", path))
    stopifnot("mock: only facebook/posts/job is supported" = path == "facebook/posts/job")
    stopifnot("mode must be SNAPSHOT or LIVE" = params$mode %in% c("SNAPSHOT", "LIVE"),
              "name required" = nzchar(params$name %||% ""),
              "description required" = nzchar(params$description %||% ""),
              "surface_ids must be a list" = is.list(params$surface_ids))
    active <- sum(vapply(mock$jobs, function(j) j$mode == "SNAPSHOT" && j$status != "DELETED", TRUE))
    if (active >= 100) stop("mock: Exceeded async snapshots limit (3790172)")
    id <- sprintf("2026-12-16-%03d-mck", length(mock$jobs) + 1L)
    mock$jobs[[id]] <- list(params = params, status = "COMPLETE", mode = "SNAPSHOT")
    mock$queries <- c(mock$queries, params$name)
    est <- jsonlite::fromJSON(mock_estimate(params))$estimated_results
    mock$usage <- mock$usage + as.integer(est)
    list(text = sprintf('{"id":"%s","query_id":"q-%s"}', id, id))
  },
  delete = function(path) {
    mock$log <- c(mock$log, paste("DELETE", path))
    id <- sub("^async/jobs/", "", path)
    mock$jobs[[id]]$status <- "DELETED"
    list(text = '{"success":true}')
  },
  get_async_job = function(job_id) {
    j <- mock$jobs[[job_id]]
    list(
      get_status = function() "complete",   # lower case on purpose: the wait helper must cope
      write_data_to_file = function(directory, filename) {
        dir.create(directory, recursive = TRUE, showWarnings = FALSE)
        p <- j$params
        s <- as.numeric(p$since); u <- as.numeric(p$until)
        pgs <- mock$pages[mock$pages$id %in% unlist(p$surface_ids), ]
        yr <- as.integer(format(as.POSIXct(s, origin = "1970-01-01", tz = "UTC"), "%Y"))
        recs <- unlist(lapply(seq_len(nrow(pgs)), function(r) {   # a job may hold several Pages
          pg <- pgs[r, ]
          n <- if (yr >= pg$dead_after) 0L else as.integer(pg$posts_per_day * (u - s) / 86400 / 20)
          if (n < 2L) return(character(0))
          # a few posts 1 hour outside the window, as the until-boundary may leak
          ts <- as.POSIXct(c(runif(n - 1, s, u), u + 1800), origin = "1970-01-01", tz = "UTC")
          views <- ifelse(runif(n) < 0.2, NA, round(rexp(n) * 5e3) + 101)
          ids <- paste0("3", sprintf("%015d", sample(1e9, n)))
          ids[n] <- ids[1]                                  # one duplicate row
          vapply(seq_len(n), function(i) mock_post_json(ids[i], pg, ts[i], views[i], TRUE), "")
        }))
        writeLines(paste0("[", paste(recs, collapse = ",\n"), "]"), file.path(directory, filename))
      }
    )
  }
)
