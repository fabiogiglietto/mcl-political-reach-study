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

# Inputs normally pasted into a notebook cell: the API list ID, the ranking
# (mixed case on purpose: the match must ignore case; some usernames are absent)
# and the Wikidata family of each ranked username.
LIST_ID <- "2026-12-14-mock"
RANK_USERNAMES <- toupper(paste0("MockPage", rev(seq_len(70))))
# family by the mock category cycle (mock_mcl.R): Sports Team, Musician/Band,
# TV Show+Comedian, Politician, Media/News, Public Figure, Kitchen, Brand,
# (none), Digital Creator, Athlete, Interest
FAM_CYCLE <- c("sport", "music", "entertainment", "brand", "culture", "screen",
               "brand", "brand", "music", "drop", "sport", "entertainment")
RANK_FAMILY <- FAM_CYCLE[(rev(seq_len(70)) - 1) %% 12 + 1]
TARGET_ROWS <- 150000            # small, so the walk must stop before the pool ends

# ---- The keyword rule: a q-less country search must fail with 3790086 -----------
res <- tryCatch(client$get(path = "facebook/posts/preview",
                           params = list("surface_countries" = list("BR"))), error = conditionMessage)
ok(is.character(res) && grepl("3790086", res), "mock refuses a posts search without q/link/post_ids/surface_ids")

# ---- Discovery, first pass: no hand coding needed --------------------------------
source(file.path(REPO, "comparison_pages_v2.R"))
cl <- function(n) classified[classified$name == paste("Mock page", n), ]
ok(!any(grepl("^POST", mock$log)), "discovery made no POST call")
ok(is.character(producers$id) && all(grepl("^[0-9]{16,17}$", producers$id)), "producer ids are 16-17 digit strings")
ok(all(page_ids %in% mock$pages$id), "no producer id was mangled (all match the true IDs)")
ok(!any(page_ids %in% mock$profiles$id), "profiles are excluded from the Page frame")
ok(is.character(classified$id), "page IDs are character after classification")
ok(all(c("keep", "screen", "drop") %in% classified$decision), "all three decisions occur")
ok(all(classified$decision[grepl("Politician|News", classified$categories)] == "drop"), "political and news categories are dropped, whatever the family")
ok(all(classified$decision[classified$family %in% "drop"] == "drop"), "Wikidata family drop is dropped")
ok(all(classified$decision[classified$family %in% "screen"] == "screen"), "Wikidata family screen is excluded")
ok(all(classified$decision[grepl("Comedian", classified$categories)] != "keep"), "comedy/talk categories are not kept")
ok(cl(9)$decision == "keep" && cl(9)$categories == "", "a Page with no category is kept on its Wikidata family")
ok(all(classified$decision[is.na(classified$family)] != "keep"), "unmatched Pages are excluded")
ok(any(classified$decision == "keep" & classified$political_ads), "Pages that ran political ads are kept and flagged")
ok(length(not_returned) >= 1, "pages missing from the lookup are reported, not silently lost")
ok(!is.unsorted(classified$wiki_rank), "Pages are ordered by the 2020 pageview rank")
ok(cl(70)$wiki_rank == 1L, "ranking matches usernames regardless of case")
ok(all(classified$wiki_rank[classified$name %in% paste("Mock page", c(13, 26, 75))] == 71L),
   "Pages without a matching username are ranked last")
ok(nrow(final) > 0 && sum(final$rows) <= TARGET_ROWS, "step 4 produced a final list within the row target")
ok(all(final$id %in% classified$id[classified$decision == "keep"]), "the final list holds kept Pages only")
ok(n_est < nrow(pool), "estimates stopped at the target, not run on the whole pool")
ok(!any(final$id %in% mock$pages$id[mock$pages$dead_after == 2022]), "Pages with 0 posts in a phase are skipped")
fam_turns <- final |> dplyr::count(family)
ok(nrow(fam_turns) >= 3 && max(fam_turns$n) - min(fam_turns$n) <= 1, "selection is round-robin across families")
ok(file.exists(audit_file) && all(audit_posts$surface_id %in% final$id), "audit sheet and posts come from the final list")
ok(!any(grepl("^POST", mock$log)), "steps 1-5 made no POST call")
calls_first <- length(mock$log)
n_final_before <- nrow(final)

# ---- Rerun: everything cached, no new calls ------------------------------------
source(file.path(REPO, "comparison_pages_v2.R"))
new_calls <- tail(mock$log, length(mock$log) - calls_first)
ok(!any(grepl("preview|lists/producers|estimate", new_calls)), "rerun makes no new list, preview or estimate calls")

# ---- Coders fill the audit (simulated), rerun -----------------------------------
af <- file.path(OUT_ROOT, COUNTRY, "audit.csv")
aud <- readr::read_csv(af, col_types = readr::cols(.default = "c"))
aud$coder1 <- "ok"; aud$coder2 <- "ok"
aud$coder2[1] <- "political"                           # disagreement: stays
aud$coder1[2] <- "political"; aud$coder2[2] <- "political"   # both: removed
readr::write_csv(aud, af, na = "")
source(file.path(REPO, "comparison_pages_v2.R"))
ok(nrow(final) == n_final_before - 1 && !aud$id[2] %in% final$id && aud$id[1] %in% final$id,
   "only Pages both coders flag are removed after the audit")

# ---- Collection ---------------------------------------------------------------
FINAL_IDS <- head(final$id, 6)
MAX_SNAPSHOTS_OVERRIDE <- 4
src <- readLines(file.path(REPO, "collect_v2.R"))
src <- sub("^MAX_SNAPSHOTS <- 90 ", "MAX_SNAPSHOTS <- MAX_SNAPSHOTS_OVERRIDE ", src)  # force the slot path
setwd(REPO)
eval(parse(text = src))
n_post <- sum(mock$log == "POST facebook/posts/job")
ok(n_post == nrow(chunks), sprintf("one job per chunk (%d jobs, %d chunks)", n_post, nrow(chunks)))
ok(all(vapply(mock$jobs, \(j) j$params$mode == "SNAPSHOT", TRUE)), "every job is SNAPSHOT")
ok(max(lengths(chunks$page_ids)) > 1, "jobs pack several Pages")
ok(all(sapply(split(chunks$page_ids, chunks$unit), \(x) setequal(unlist(x), FINAL_IDS))) &&
     n_distinct(chunks$unit) == 5, "every Page is in one job per year")
ok(all(chunks$est <= SPLIT_ABOVE), "every job's estimate is under SPLIT_ABOVE")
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
