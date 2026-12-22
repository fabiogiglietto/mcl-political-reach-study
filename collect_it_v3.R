# =============================================================================
# Italy, version 3: the collections of plan_it_v3.md, step "Data"
#
# Runs in the SRE (R), beside collect_v2.R. By default it makes estimate
# calls only. To spend budget, set RUN_SETS to the approved set(s) and
# ESTIMATE_ONLY <- FALSE in an earlier line. Prints counts only.
#
#   pol_2020     politicians, 5 Jan 2020 - 2 Jan 2021
#   comp_2020    comparison Pages, same period
#   pol_2025     politicians, 1 Sep - 31 Dec 2025 (re-reads Sep-Nov 2025)
#   pol_2026     politicians, 1 Jan - 28 Nov 2026
#   comp_forward comparison Pages, 30 Nov 2025 - 28 Nov 2026
#   drift        politicians, 4 random weeks of 2021 - August 2025, read again
#
# Estimates of 22 December 2026 (rows): pol_2020 656,000; comp_2020 122,000;
# pol_2025 241,000; pol_2026 665,000; comp_forward 71,000; drift 38,900. Total
# 1.79M, 2.15M with the 20% margin, against 1M rows a week: three budget weeks.
# One politician (656 posts in 2021-2025) is no longer in MCL and is left out.
#
# Politicians: the frozen roster of the December 2025 file, not today's lists.
# =============================================================================
if (!exists("ESTIMATE_ONLY")) ESTIMATE_ONLY <- TRUE
if (!exists("V3_ROOT")) V3_ROOT <- "/home/jovyan/itapol/v3"                 # home: raw files are large
if (!exists("POL_FILE")) POL_FILE <- "/home/jovyan/shared/itapol/final_dataset/cleaned_data/cleaned_posts_20251226_095115.rds"
if (!exists("COMP_POSTS")) COMP_POSTS <- "/home/jovyan/shared/itapol/r39_comparison/IT/comparison_posts_IT.rds"
if (!exists("SCRIPT")) SCRIPT <- "collect_v2.R"
dir.create(V3_ROOT, recursive = TRUE, showWarnings = FALSE)
utc <- function(d, t = "00:00:00") as.POSIXct(paste(d, t), tz = "UTC")
units <- function(unit, from, to) dplyr::tibble(unit = unit, start = utc(from), end = utc(to, "23:59:59"))

roster_file <- file.path(V3_ROOT, "roster.rds")                             # account IDs and groups, stays in the SRE
if (file.exists(roster_file)) roster <- readRDS(roster_file) else {
  p <- readRDS(POL_FILE)
  p <- data.frame(id = as.character(p$surface.id), main_list = as.character(p$main_list))
  roster <- list(pol = dplyr::count(p, id, main_list, name = "posts_2021_25"),
                 comp = unique(as.character(readRDS(COMP_POSTS)$surface.id)))
  rm(p); invisible(gc())
  stopifnot("an account is in two groups" = !anyDuplicated(roster$pol$id),
            "account IDs must be plain digits" = all(grepl("^[0-9]{6,}$", c(roster$pol$id, roster$comp))),
            "an account is both politician and comparison" = !any(roster$comp %in% roster$pol$id))
  saveRDS(roster, roster_file)
}
cat("Politicians:", nrow(roster$pol), "accounts |", paste(names(table(roster$pol$main_list)), table(roster$pol$main_list), collapse = ", "),
    "| comparison:", length(roster$comp), "Pages\n")

# One invalid ID makes MCL reject the whole call (subcode 3790088), so invalid IDs
# are isolated by bisection with free estimates, reported and left out.
if (!exists("client")) {
  library(reticulate)
  client <- import("metacontentlibraryapi")$MetaContentLibraryAPIClient
}
client$set_default_version("6.0")
invalid_ids <- function(ids) {
  Sys.sleep(1.05)
  bad <- tryCatch({
    client$get(path = "facebook/posts/estimate", params = list("surface_ids" = as.list(ids),
      "since" = as.integer(utc("2021-03-01")), "until" = as.integer(utc("2021-03-07")))); FALSE
  }, error = function(e) if (grepl("3790088", conditionMessage(e))) TRUE else stop(e))
  if (!bad) return(character())
  if (length(ids) == 1) return(ids)
  h <- length(ids) %/% 2
  c(invalid_ids(ids[seq_len(h)]), invalid_ids(ids[-seq_len(h)]))
}
invalid_file <- file.path(V3_ROOT, "invalid_ids.rds")
if (file.exists(invalid_file)) invalid <- readRDS(invalid_file) else {
  all_ids <- c(roster$pol$id, roster$comp)
  invalid <- unlist(lapply(split(all_ids, (seq_along(all_ids) - 1) %/% 250), invalid_ids), use.names = FALSE)
  invalid <- as.character(invalid); saveRDS(invalid, invalid_file)
}
bad <- roster$pol[roster$pol$id %in% invalid, ]
cat("Invalid IDs:", length(invalid), "| politicians", nrow(bad), "| comparison", sum(roster$comp %in% invalid),
    "| politicians' IDs above 2^53:", sum(as.numeric(bad$id) > 2^53), "\n")
if (nrow(bad)) print(as.data.frame(dplyr::summarise(dplyr::group_by(bad, main_list), accounts = dplyr::n(), posts_2021_25 = sum(posts_2021_25))))
cat("Share of the politicians' 2021-2025 posts from invalid IDs:", round(100 * sum(bad$posts_2021_25) / sum(roster$pol$posts_2021_25), 2), "%\n")
roster$pol <- roster$pol[!roster$pol$id %in% invalid, ]; roster$comp <- setdiff(roster$comp, invalid)

sundays <- seq(as.Date("2021-01-03"), as.Date("2025-08-24"), by = 7)
set.seed(20261222); drift <- sort(sample(sundays, 4))
SETS <- list(
  pol_2020     = list(ids = roster$pol$id, units = units("p2020", "2020-01-05", "2021-01-02")),
  comp_2020    = list(ids = roster$comp,   units = units("c2020", "2020-01-05", "2021-01-02")),
  pol_2025     = list(ids = roster$pol$id, units = units("p2025", "2025-09-01", "2025-12-31")),
  pol_2026     = list(ids = roster$pol$id, units = units("p2026", "2026-01-01", "2026-11-28")),
  comp_forward = list(ids = roster$comp,   units = units("c2026", "2025-11-30", "2026-11-28")),
  drift        = list(ids = roster$pol$id, units = units(paste0("d", format(drift, "%Y%m%d")), drift, drift + 6)))
if (!exists("RUN_SETS")) RUN_SETS <- names(SETS)
stopifnot(all(RUN_SETS %in% names(SETS)))
cat("Drift weeks:", format(drift), "\n")

result <- list()
for (s in RUN_SETS) {
  cat("\n=====", s, "=====\n")
  e <- new.env(parent = globalenv())
  e$COUNTRY <- "IT"; e$FINAL_IDS <- SETS[[s]]$ids; e$UNITS <- SETS[[s]]$units
  e$COLLECT_DIR <- file.path(V3_ROOT, s); e$JOB_MODE <- "LIVE"; e$SAME_MONTH <- FALSE
  e$JOB_PREFIX <- paste("IT v3", s); e$JOB_WHAT <- paste("Italian study v3,", s); e$ESTIMATE_ONLY <- ESTIMATE_ONLY
  msg <- tryCatch({ sys.source(SCRIPT, envir = e); "finished" }, collect_done = conditionMessage)
  result[[s]] <- data.frame(set = s, accounts = length(e$FINAL_IDS), jobs = nrow(e$chunks), rows = sum(e$chunks$est),
                            with_margin = 1.2 * sum(e$chunks$est), status = msg)
}
result <- do.call(rbind, result); cat("\n"); print(result, row.names = FALSE)
cat("Total rows", sum(result$rows), "| with 20% margin", sum(result$with_margin), "| budget headroom now", e$headroom(), "\n")
if (ESTIMATE_ONLY) cat("ESTIMATE_ONLY: no job was submitted and no budget was spent.\n")
