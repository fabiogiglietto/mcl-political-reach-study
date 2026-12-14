# Offline test of comparison_pages_v2.R and collect_v2.R against mock_mcl.R.
# Run from the repository root:  Rscript mock/run_mock.R [strings|objects]
# Writes only under a temporary directory. Nothing here talks to MCL.

.libPaths(c("~/R/lib", .libPaths()))
args <- commandArgs(trailingOnly = TRUE)
MOCK_CAT_SHAPE <- if (length(args)) args[1] else "strings"
Sys.sleep <- function(time) invisible(NULL)            # no real waiting offline
REPO <- getwd()
OUT_ROOT <- file.path(tempdir(), "comparison_pages")
COUNTRY <- "BR"
ok <- function(cond, what) { cat(if (cond) "PASS" else "FAIL", "-", what, "\n"); if (!cond) quit(status = 1) }

source(file.path(REPO, "mock", "mock_mcl.R"))

# Inputs normally pasted into a notebook cell: the API list ID and the ranking
# (mixed case on purpose: the match must ignore case). Some usernames are absent.
LIST_ID <- "2026-12-14-mock"
RANK_USERNAMES <- toupper(paste0("MockPage", rev(seq_len(70))))

# ---- The keyword rule: a q-less country search must fail with 3790086 -----------
res <- tryCatch(client$get(path = "facebook/posts/preview",
                           params = list("surface_countries" = list("BR"))), error = conditionMessage)
ok(is.character(res) && grepl("3790086", res), "mock refuses a posts search without q/link/post_ids/surface_ids")

# ---- Discovery, first pass: stops after writing coding.csv --------------------
source(file.path(REPO, "comparison_pages_v2.R"))
ok(!any(grepl("^POST", mock$log)), "discovery made no POST call")
ok(is.character(producers$id) && all(grepl("^[0-9]{16,17}$", producers$id)), "producer ids are 16-17 digit strings")
ok(all(page_ids %in% mock$pages$id), "no producer id was mangled (all match the true IDs)")
ok(!any(page_ids %in% mock$profiles$id), "profiles are excluded from the Page frame")
ok(is.character(classified$id), "page IDs are character after classification")
ok(all(c("keep", "screen", "drop") %in% classified$decision), "all three decisions occur")
ok(any(classified$n_cats == 0) && all(classified$decision[classified$n_cats == 0] == "screen"), "pages with no category go to the screen")
ok(all(classified$decision[grepl("Politician|News", classified$categories)] == "drop"), "political and news pages are dropped")
ok(length(not_returned) >= 1, "pages missing from the lookup are reported, not silently lost")
ok(!is.unsorted(classified$wiki_rank), "Pages are ordered by the 2020 pageview rank")
ok(classified$wiki_rank[classified$name == "Mock page 70"] == 1L, "ranking matches usernames regardless of case")
ok(all(classified$wiki_rank[classified$name %in% paste("Mock page", c(13, 26, 75))] == 71L),
   "Pages without a matching username are ranked last")
ok(all(screen_posts$surface_id %in% to_screen$id) && nrow(to_screen) <= SCREEN_MAX, "screen posts come only from the screened Pages")
calls_first <- length(mock$log)

# ---- Rerun: everything cached, no new calls for steps 1-4 ------------------------
source(file.path(REPO, "comparison_pages_v2.R"))
new_calls <- tail(mock$log, length(mock$log) - calls_first)
ok(!any(grepl("preview|lists/producers", new_calls)), "rerun of steps 1-4 makes no new list or preview calls")

# ---- Coders fill the sheet (simulated), rerun for step 5 ----------------------
cf <- file.path(OUT_ROOT, COUNTRY, "coding.csv")
cod <- readr::read_csv(cf, col_types = readr::cols(.default = "c"))
cod$family <- ifelse(grepl("Sport|Athlete", cod$categories), "sport",
              ifelse(grepl("Music|Artist", cod$categories), "music",
              ifelse(grepl("Kitchen|Recipe|Food", cod$categories), "food", "other")))
cod$coder1 <- ifelse(cod$reason == "all categories non-political", "keep", "drop")
cod$coder2 <- cod$coder1; cod$coder2[2] <- setdiff(c("keep", "drop"), cod$coder1[2])
readr::write_csv(cod, cf, na = "")
source(file.path(REPO, "comparison_pages_v2.R"))
ok(exists("final") && nrow(final) > 0, "step 5 produced a final list")
ok(sum(final$rows) <= TARGET_ROWS, "final list fits the row target")
ok(!any(grepl("^POST", mock$log)), "step 5 made no POST call")

# ---- Collection ---------------------------------------------------------------
FINAL_IDS <- head(final$page_id, 6)
MAX_SNAPSHOTS_OVERRIDE <- 4
src <- readLines(file.path(REPO, "collect_v2.R"))
src <- sub("^MAX_SNAPSHOTS <- 90 ", "MAX_SNAPSHOTS <- MAX_SNAPSHOTS_OVERRIDE ", src)  # force the slot path
setwd(REPO)
eval(parse(text = src))
n_post <- sum(mock$log == "POST facebook/posts/job")
ok(n_post == nrow(chunks), sprintf("one job per chunk (%d jobs, %d chunks)", n_post, nrow(chunks)))
ok(all(vapply(mock$jobs, \(j) j$params$mode == "SNAPSHOT", TRUE)), "every job is SNAPSHOT")
ok(any(grepl("^DELETE async/jobs/", mock$log)), "slots were freed by deleting downloaded jobs")
ok(all(posts$ct >= WINDOW_START & posts$ct <= WINDOW_END), "posts outside the window were dropped")
ok(!anyDuplicated(posts$id), "duplicate post IDs were removed")
ok(is.character(posts$surface.id) && all(posts$surface.id %in% FINAL_IDS), "surface.id character and in FINAL_IDS")
ok(all(weekly$week >= as.Date("2021-01-03") & format(weekly$week, "%w") == "0"), "weeks start on Sunday")

# ---- Rerun collection: must not resubmit --------------------------------------
eval(parse(text = src))
ok(sum(mock$log == "POST facebook/posts/job") == n_post, "rerun of collect_v2.R submitted nothing new")

# ---- Missing field stops the run before any submission ------------------------
mock_post_json_orig <- mock_post_json
mock_post_json <- function(...) sub('"views":[0-9]+,', "", mock_post_json_orig(...))
unlink(file.path(OUT_ROOT, "BR", "collection"), recursive = TRUE)
before <- sum(mock$log == "POST facebook/posts/job")
res <- tryCatch({ eval(parse(text = src)); "ran" }, error = function(e) conditionMessage(e))
ok(grepl("statistics.views", res) && sum(mock$log == "POST facebook/posts/job") == before,
   "missing statistics.views stops collection before any job is submitted")
cat("\nAll checks passed (page_categories shape:", MOCK_CAT_SHAPE, ")\n")
