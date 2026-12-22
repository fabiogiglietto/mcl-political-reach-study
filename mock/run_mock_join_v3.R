# Offline test of join_v3.R on simulated readings with known answers.
# Run from the repository root:  Rscript mock/run_mock_join_v3.R
# With ADDED=1 in the environment: the same with an account the paper's cleaning lost.
.libPaths(c("~/R/lib", .libPaths())); suppressMessages(library(dplyr))
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
for (e in parse("scripts/utils.R")) if (is.call(e) && identical(e[[1]], as.name("<-")) &&
  as.character(e[[2]])[1] %in% c("impute_views", "calculate_imputation_params")) eval(e)
d <- tempfile("join"); dir.create(d); V3_ROOT <- file.path(d, "v3"); COMP_DIR <- file.path(d, "IT"); dir.create(COMP_DIR)
PAPER_WEEKLY <- file.path(d, "weekly_aggregation_mock.rds"); PAPER_RAW <- file.path(d, "raw", "italian_political_accounts_mock.rds"); dir.create(dirname(PAPER_RAW)); PAPER_POSTS0 <- file.path(d, "cleaned_posts_mock.rds")
set.seed(7); G <- c("MPs_Reelected", "MPs_New", "Prominent_Politicians", "Extremists")
pid <- paste0("10000000000000", 101:140); cid <- paste0("20000000000000", 101:115); grp <- rep(G, 10)

# The truth: one row per post, both groups, 1 Jan 2020 - 2 Dec 2026, 0-3 posts a day each
days <- seq(as.Date("2020-01-01"), as.Date("2026-12-02"), by = 1)
truth <- function(ids, base) { x <- expand.grid(day = days, surface.id = ids, stringsAsFactors = FALSE)
  x <- x[rep(seq_len(nrow(x)), rpois(nrow(x), .6)), ]; n <- nrow(x)
  data.frame(id = sprintf("%.0f", base + seq_len(n)), surface.id = x$surface.id,
    post_owner.id = sample(c("own", "999999999999999", "non_public_7_non_public", NA), n, TRUE, c(.9, .07, .02, .01)), text = "testo", content_type = ifelse(runif(n) < .02, NA, "photo"),
    ct = as.POSIXct(x$day, tz = "UTC") + sample(0:86399, n, TRUE), statistics.views = { v <- round(exp(rnorm(n, 6.5, 1.3))); ifelse(v < 100, NA, v) },
    statistics.reaction_count = rpois(n, 40), statistics.share_count = rpois(n, 5), statistics.comment_count = rpois(n, 8)) }
fix <- function(x) { v <- x$statistics.views; x$statistics.reaction_count[ifelse(is.na(v), 0, v) > 5000 & runif(nrow(x)) < .5] <- NA   # Meta's fault: the most viewed posts
  k <- x$post_owner.id %in% "own"; x$post_owner.id[k] <- x$surface.id[k]; x }
P <- fix(truth(pid, 3e15)); C <- fix(truth(cid, 4e15))
cutd <- function(x, a, b) x[as.Date(x$ct) >= a & as.Date(x$ct) <= b, ]
put <- function(x, set) { dir.create(file.path(V3_ROOT, set), recursive = TRUE, showWarnings = FALSE); saveRDS(x, file.path(V3_ROOT, set, "comparison_posts_IT.rds")) }
put(cutd(P, "2020-01-05", "2021-01-02"), "pol_2020"); put(cutd(C, "2020-01-05", "2021-01-02"), "comp_2020")
p25 <- cutd(P, "2025-09-01", "2025-12-31"); p25 <- p25[!p25$surface.id %in% pid[4], ]        # one extremist account is gone
p25$statistics.views <- round(p25$statistics.views * 1.02); put(p25, "pol_2025")             # and views have grown
saveRDS(list(pol = data.frame(id = pid, main_list = grp, posts_2021_25 = 1L), comp = cid), file.path(V3_ROOT, "roster.rds"))
saveRDS(cutd(C, "2021-01-03", "2025-11-29"), file.path(COMP_DIR, "comparison_posts_IT.rds"))
saveRDS(list(pages = data.frame(id = cid, username = paste0("p", cid))), file.path(COMP_DIR, "pages.rds"))

# The paper's file, made with the notebook's own imputation functions
nb <- jsonlite::fromJSON("notebooks/02_data_cleaning.ipynb", simplifyVector = FALSE)$cells
code <- paste(unlist(lapply(nb, \(k) if (k$cell_type == "code") c(unlist(k$source), "\n"))), collapse = "")
code <- sub("(?s)\ncompute_imputation_stats <- .*", "", code, perl = TRUE)
for (e in parse(text = code)) if (is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]]) &&
  grepl("^IMPUTATION_|^POOLED_|^derive_imputation_ratio$|^generate_imputed_values$", as.character(e[[2]]))) eval(e)
pp <- cutd(P, "2021-01-01", "2025-11-30"); pp$date <- as.Date(pp$ct); pp$week <- pp$date - as.integer(format(pp$date, "%w"))
pp$main_list <- grp[match(pp$surface.id, pid)]; pp$views_imputed <- is.na(pp$statistics.views)
raw0 <- pp[setdiff(names(pp), c("week", "main_list", "views_imputed", "ct"))]                  # before the cleaning; some posts have two copies
two <- raw0[is.na(raw0$statistics.reaction_count) & raw0$date < as.Date("2025-09-01") & raw0$date >= as.Date("2021-01-03"), ][1:5, ]; two$statistics.reaction_count <- 12345L
saveRDS(rbind(raw0, two, raw0[1:20, ]), PAPER_RAW)
if (nzchar(Sys.getenv("ADDED"))) {                          # one more account, never with a reaction count
  AID <- "10000000000000999"; X <- truth(AID, 5e15); X$post_owner.id <- AID; X$statistics.reaction_count <- NA; P <- rbind(P, X)
  put(cutd(X, "2020-01-05", "2021-01-02"), "add_2020"); put(cutd(X, "2025-09-01", "2025-12-31"), "add_2025")
  y <- cutd(X, "2021-01-01", "2025-11-30"); y$date <- as.Date(y$ct); z <- readRDS(PAPER_RAW); saveRDS(rbind(z, y[names(z)]), PAPER_RAW)
  o <- readRDS(file.path(V3_ROOT, "roster.rds")); o$pol$added <- FALSE
  o$pol <- rbind(o$pol, data.frame(id = AID, main_list = G[1], posts_2021_25 = nrow(y), added = TRUE)); saveRDS(o, file.path(V3_ROOT, "roster.rds"))
}
for (g in G) { k <- pp$main_list == g; r <- derive_imputation_ratio(pp$statistics.views[k])$ratio
  k <- which(k & pp$views_imputed); pp$statistics.views[k] <- generate_imputed_values(length(k), r) }
pp <- pp[!is.na(pp$statistics.reaction_count), ]; pp$ct <- NULL; saveRDS(pp, PAPER_POSTS0)
wk <- pp |> filter(week >= as.Date("2021-01-03"), week <= as.Date("2025-11-23")) |> group_by(week, main_list) |>
  summarise(n_posts = n(), n_accounts = n_distinct(surface.id), avg_views = mean(statistics.views), avg_reactions = mean(statistics.reaction_count),
            avg_shares = mean(statistics.share_count), avg_comments = mean(statistics.comment_count), .groups = "drop")
saveRDS(wk, PAPER_WEEKLY)

run <- function(...) {                                      # fresh environment; returns it, or the error message
  e <- new.env(parent = globalenv()); a <- list(...); for (k in names(a)) assign(k, a[[k]], e)
  tryCatch({ capture.output(sys.source("join_v3.R", envir = e)); e }, error = function(err) conditionMessage(err))
}
if (nzchar(Sys.getenv("ADDED"))) {
  put(cutd(P, "2026-01-01", "2026-11-28"), "pol_2026"); put(cutd(C, "2025-11-30", "2026-11-28"), "comp_forward")
  e <- run(); if (is.character(e)) { cat(e, "\n"); quit(status = 1) }
  pol <- readRDS(e$OUT[["posts"]]); pr <- readRDS(e$OUT[["p_posts"]]); w <- readRDS(e$OUT[["weekly"]])
  check(setequal(pol$id[pol$surface.id == AID], cutd(X, "2020-01-05", "2026-11-28")$id), "added account: every post of 2020-2026, each once")
  check(all(pol$main_list[pol$surface.id == AID] == G[1]) && all(pol$restored[pol$surface.id == AID]) && !AID %in% pr$surface.id, "it is in its group, and not in the published rule")
  check(max(w$n_accounts[w$main_list == G[1]]) == 11 && all(is.finite(w$avg_reactions)), "it counts in the weekly file, and leaves reactions defined")
  file.remove(file.path(V3_ROOT, "add_2025", "comparison_posts_IT.rds"))
  check(grepl("not collected yet", m <- run(OVERWRITE = TRUE)) && grepl("add_2025", m), "without its collection the join stops")
  cat("\nAll checks passed\n"); quit(status = 0)
}
m <- run(); check(is.character(m) && grepl("not collected yet", m) && grepl("pol_2026", m), "without the 2026 readings the full join stops and says why")
e <- run(WIN_END = "2025-11-29"); if (is.character(e)) cat(e, "\n")
check(is.environment(e) && e$n_weeks == 308 && max(e$pol$date) == as.Date("2025-11-29"), "2020-2025 can be joined alone (308 weeks)")
put(cutd(P, "2026-01-01", "2026-11-28"), "pol_2026"); put(cutd(C, "2025-11-30", "2026-11-28"), "comp_forward")
e <- run(); if (is.character(e)) cat(e, "\n")
check(is.environment(e) && e$n_weeks == 360, "full join: 360 weeks")

pol <- readRDS(e$OUT[["posts"]]); w <- readRDS(e$OUT[["weekly"]]); cp <- readRDS(e$OUT[["cposts"]])
expd <- cutd(P, "2020-01-05", "2026-11-28"); 
expd <- expd[!(expd$surface.id == pid[4] & as.Date(expd$ct) >= "2025-09-01" & as.Date(expd$ct) <= "2025-12-31"), ]
check(setequal(pol$id, expd$id) && !anyDuplicated(pol$id), "politicians: every collected post once, also those without reactions")
ce <- cutd(C, "2020-01-05", "2026-11-28"); pr <- readRDS(e$OUT[["p_posts"]]); cr <- readRDS(e$OUT[["p_cposts"]])
check(setequal(cp$id, ce$id) && !anyDuplicated(cp$id), "comparison: every collected post once")
check(setequal(pr$id, expd$id[!is.na(expd$statistics.reaction_count)]) && setequal(cr$id, ce$id[!is.na(ce$statistics.reaction_count)]), "published_rule: the same without the posts that lack reactions")
gone <- setdiff(raw0$id, pp$id); per <- as.Date(P$ct[match(gone, P$id)])
check(setequal(pol$id[pol$restored], gone[per >= "2021-01-03" & per <= "2025-08-31"]), "exactly the posts the paper removed are restored, only in its period")
check(all(pol$statistics.reaction_count[match(two$id, pol$id)] == 12345) && !any(two$id %in% pr$id), "a count found in another copy of a restored post is used, and the published rule still leaves the post out")
wa <- pol |> filter(week == w$week[700], main_list == w$main_list[700])
check(w$avg_reactions[700] == mean(wa$statistics.reaction_count, na.rm = TRUE) && w$avg_views[700] == mean(wa$statistics.views) && w$n_posts[700] == nrow(wa), "missing reactions are left out of the reactions mean only")
pw <- readRDS(e$OUT[["p_weekly"]]); check(mean(w$avg_views) > 1.05 * mean(pw$avg_views), "weekly views are higher than under the published rule")
i <- match(pol$id, P$id)
src <- cut(pol$date, as.Date(c("2020-01-01", "2021-01-03", "2025-09-01", "2026-01-01", "2027-01-01")), c("pol_2020", "paper", "pol_2025", "pol_2026"), right = FALSE)
check(all(as.character(src) == pol$source), "every day comes from the planned reading")
check(all(pol$date == as.Date(P$ct[i])) && all(format(pol$week, "%w") == "0") && all(pol$date - pol$week < 7), "dates and Sunday weeks are right")
obs <- !pol$views_imputed; f <- ifelse(pol$source == "pol_2025", 1.02, 1)
check(all(pol$statistics.views[obs] == round(P$statistics.views[i][obs] * f[obs])), "observed views unchanged, new reading used from September 2025")
check(identical(is.na(P$statistics.views[i]), pol$views_imputed) && all(pol$statistics.views[!obs] %in% 1:100) && !anyNA(pol$statistics.views), "withheld views imputed between 1 and 100")
k <- pol$source == "paper" & !pol$restored; j <- match(pol$id[k], pp$id); check(all(pol$statistics.views[k] == pp$statistics.views[j]), "the paper's imputed values are kept")
v <- P$statistics.views; check(abs(e$nb_ratio(v) - derive_imputation_ratio(v)$ratio) < 1e-12 && e$nb_ratio(v[1:50]) == derive_imputation_ratio(v[1:50])$ratio, "imputation ratio equals the notebook's function")
set.seed(3); a <- e$nb_impute(5000, .8); set.seed(3); check(identical(a, generate_imputed_values(5000, .8)), "imputed values equal the notebook's function")
check(identical(pol$post_owner.id, P$post_owner.id[i]) && any(grepl("^non_public", pol$post_owner.id)), "owners kept, masked ones included")
x <- p25; x$id[1] <- "3e+15"; put(x, "pol_2025"); check(grepl("not plain digits", run(OVERWRITE = TRUE)), "a post ID stored as a number stops the join"); put(p25, "pol_2025")
check(all(names(wk) %in% names(w)) && identical(names(w), names(pw)) && nrow(w) == 360 * 4, "weekly file has the published columns, 360 weeks x 4 groups")
check(anyNA(cp$statistics.views) && file.exists(e$OUT[["pages"]]), "comparison views left missing for the analysis scripts; pages.rds beside")
check(nrow(e$jt) == 3 * 4 + 2 && all(e$jt$posts_before > 0 & e$jt$posts_after > 0), "join table: five joins")

z <- readRDS(PAPER_RAW); saveRDS(z[-match(pp$id[9], z$id), ][z$id[-match(pp$id[9], z$id)] != pp$id[9], ], PAPER_RAW)
check(grepl("not the file", run(OVERWRITE = TRUE)), "a raw file that is not the paper's stops the join")
z2 <- z; x <- z[30, ]; x$id <- "3999999999999999"; x$statistics.reaction_count <- 1L; saveRDS(rbind(z, x), PAPER_RAW)
check(grepl("another reason", run(OVERWRITE = TRUE)), "a post removed for another reason stops the join"); saveRDS(z, PAPER_RAW)
check(grepl("exist already", run()), "existing output is not overwritten")
x <- P[as.Date(P$ct) != "2026-05-05", ]; put(cutd(x, "2026-01-01", "2026-11-28"), "pol_2026")
check(grepl("no posts on 1 days, first 2026-05-05", run(OVERWRITE = TRUE)), "a missing day stops the join"); put(cutd(P, "2026-01-01", "2026-11-28"), "pol_2026")
x <- p25; x$ct <- x$ct + 7200; put(x, "pol_2025"); check(grepl("time zone", run(OVERWRITE = TRUE)), "a time-zone shift between readings stops the join"); put(p25, "pol_2025")
x <- wk; x$avg_views[500] <- x$avg_views[500] * 1.001; saveRDS(x, PAPER_WEEKLY)
check(grepl("not reproduced", run(OVERWRITE = TRUE)), "a difference from the published weekly means stops the join"); saveRDS(wk, PAPER_WEEKLY)
x <- p25; x$surface.id[1] <- "555555555555555"; put(x, "pol_2025"); check(grepl("outside the roster", run(OVERWRITE = TRUE)), "an unknown account stops the join"); put(p25, "pol_2025")

# The analysis scripts read the output
s <- new.env(parent = globalenv()); s$COUNTRY <- "IT"; s$WEEKLY_FILE <- e$OUT[["weekly"]]; s$COMP_FILE <- e$OUT[["cweekly"]]
out <- capture.output(sys.source("its_meta_dates.R", envir = s))
l <- grep("rebuilt vs used", out, value = TRUE); r <- as.numeric(regmatches(l, gregexpr("(?<=pol |comp )[0-9.e-]+", l, perl = TRUE))[[1]])
check(grepl("weeks: 360", l) && all(r < 1e-9), "its_meta_dates.R runs on the joined files and rebuilds the same series")
s <- new.env(parent = globalenv()); s$COUNTRY <- "IT"; s$WEEKLY_FILE <- e$OUT[["p_weekly"]]; s$COMP_FILE <- e$OUT[["p_cweekly"]]
l <- grep("rebuilt vs used", capture.output(sys.source("its_meta_dates.R", envir = s)), value = TRUE)
r <- as.numeric(regmatches(l, gregexpr("(?<=pol |comp )[0-9.e-]+", l, perl = TRUE))[[1]])
check(grepl("weeks: 360", l) && all(r < 1e-9), "and on the published_rule files")
cat("\nAll checks passed\n")
