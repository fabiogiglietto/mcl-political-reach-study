# Offline test of join_v3.R on simulated readings with known answers.
# Run from the repository root:  Rscript mock/run_mock_join_v3.R
.libPaths(c("~/R/lib", .libPaths())); suppressMessages(library(dplyr))
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
for (e in parse("scripts/utils.R")) if (is.call(e) && identical(e[[1]], as.name("<-")) &&
  as.character(e[[2]])[1] %in% c("impute_views", "calculate_imputation_params")) eval(e)
d <- tempfile("join"); dir.create(d); V3_ROOT <- file.path(d, "v3"); COMP_DIR <- file.path(d, "IT"); dir.create(COMP_DIR)
PAPER_WEEKLY <- file.path(d, "weekly_aggregation_mock.rds"); PAPER_POSTS0 <- file.path(d, "cleaned_posts_mock.rds")
set.seed(7); G <- c("MPs_Reelected", "MPs_New", "Prominent_Politicians", "Extremists")
pid <- paste0("10000000000000", 101:140); cid <- paste0("20000000000000", 101:115); grp <- rep(G, 10)

# The truth: one row per post, both groups, 1 Jan 2020 - 2 Dec 2026, 0-3 posts a day each
days <- seq(as.Date("2020-01-01"), as.Date("2026-12-02"), by = 1)
truth <- function(ids, base) { x <- expand.grid(day = days, surface.id = ids, stringsAsFactors = FALSE)
  x <- x[rep(seq_len(nrow(x)), rpois(nrow(x), .6)), ]; n <- nrow(x)
  data.frame(id = sprintf("%.0f", base + seq_len(n)), surface.id = x$surface.id,
    post_owner.id = sample(c("own", "999999999999999", "non_public_7_non_public", NA), n, TRUE, c(.9, .07, .02, .01)), text = "testo", content_type = ifelse(runif(n) < .02, NA, "photo"),
    ct = as.POSIXct(x$day, tz = "UTC") + sample(0:86399, n, TRUE), statistics.views = { v <- round(exp(rnorm(n, 6.5, 1.3))); ifelse(v < 100, NA, v) },
    statistics.reaction_count = ifelse(runif(n) < .01, NA, rpois(n, 40)), statistics.share_count = rpois(n, 5), statistics.comment_count = rpois(n, 8)) }
fix <- function(x) { k <- x$post_owner.id %in% "own"; x$post_owner.id[k] <- x$surface.id[k]; x }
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
m <- run(); check(is.character(m) && grepl("not collected yet", m) && grepl("pol_2026", m), "without the 2026 readings the full join stops and says why")
e <- run(WIN_END = "2025-11-29"); if (is.character(e)) cat(e, "\n")
check(is.environment(e) && e$n_weeks == 308 && max(e$pol$date) == as.Date("2025-11-29"), "2020-2025 can be joined alone (308 weeks)")
put(cutd(P, "2026-01-01", "2026-11-28"), "pol_2026"); put(cutd(C, "2025-11-30", "2026-11-28"), "comp_forward")
e <- run(); if (is.character(e)) cat(e, "\n")
check(is.environment(e) && e$n_weeks == 360, "full join: 360 weeks")

pol <- readRDS(e$OUT[["posts"]]); w <- readRDS(e$OUT[["weekly"]]); cp <- readRDS(e$OUT[["cposts"]])
expd <- cutd(P, "2020-01-05", "2026-11-28"); expd <- expd[!is.na(expd$statistics.reaction_count), ]
expd <- expd[!(expd$surface.id == pid[4] & as.Date(expd$ct) >= "2025-09-01" & as.Date(expd$ct) <= "2025-12-31"), ]
check(setequal(pol$id, expd$id) && !anyDuplicated(pol$id), "politicians: exactly the expected posts, each once")
u <- readRDS(e$OUT[["uposts"]]); ce <- cutd(C, "2020-01-05", "2026-11-28")
check(setequal(cp$id, ce$id[!is.na(ce$statistics.reaction_count)]) && !anyDuplicated(cp$id), "comparison: exactly the expected posts, without those that lack reactions")
check(setequal(u$id, ce$id) && !anyDuplicated(u$id) && nrow(u) > nrow(cp), "comparison, unfiltered: every collected post once")
i <- match(pol$id, P$id)
src <- cut(pol$date, as.Date(c("2020-01-01", "2021-01-03", "2025-09-01", "2026-01-01", "2027-01-01")), c("pol_2020", "paper", "pol_2025", "pol_2026"), right = FALSE)
check(all(as.character(src) == pol$source), "every day comes from the planned reading")
check(all(pol$date == as.Date(P$ct[i])) && all(format(pol$week, "%w") == "0") && all(pol$date - pol$week < 7), "dates and Sunday weeks are right")
obs <- !pol$views_imputed; f <- ifelse(pol$source == "pol_2025", 1.02, 1)
check(all(pol$statistics.views[obs] == round(P$statistics.views[i][obs] * f[obs])), "observed views unchanged, new reading used from September 2025")
check(identical(is.na(P$statistics.views[i]), pol$views_imputed) && all(pol$statistics.views[!obs] %in% 1:100) && !anyNA(pol$statistics.views), "withheld views imputed between 1 and 100")
j <- match(pol$id[pol$source == "paper"], pp$id); check(all(pol$statistics.views[pol$source == "paper"] == pp$statistics.views[j]), "the paper's imputed values are kept")
v <- P$statistics.views; check(abs(e$nb_ratio(v) - derive_imputation_ratio(v)$ratio) < 1e-12 && e$nb_ratio(v[1:50]) == derive_imputation_ratio(v[1:50])$ratio, "imputation ratio equals the notebook's function")
set.seed(3); a <- e$nb_impute(5000, .8); set.seed(3); check(identical(a, generate_imputed_values(5000, .8)), "imputed values equal the notebook's function")
check(identical(pol$post_owner.id, P$post_owner.id[i]) && any(grepl("^non_public", pol$post_owner.id)), "owners kept, masked ones included")
x <- p25; x$id[1] <- "3e+15"; put(x, "pol_2025"); check(grepl("not plain digits", run(OVERWRITE = TRUE)), "a post ID stored as a number stops the join"); put(p25, "pol_2025")
check(all(names(wk) %in% names(w)) && nrow(w) == 360 * 4, "weekly file has the published columns, 360 weeks x 4 groups")
check(anyNA(cp$statistics.views) && file.exists(e$OUT[["pages"]]), "comparison views left missing for the analysis scripts; pages.rds beside")
check(nrow(e$jt) == 3 * 4 + 2 && all(e$jt$posts_before > 0 & e$jt$posts_after > 0), "join table: five joins")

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
s <- new.env(parent = globalenv()); s$COUNTRY <- "IT"; s$WEEKLY_FILE <- e$OUT[["weekly"]]; s$COMP_FILE <- e$OUT[["uweekly"]]
l <- grep("rebuilt vs used", capture.output(sys.source("its_meta_dates.R", envir = s)), value = TRUE)
r <- as.numeric(regmatches(l, gregexpr("(?<=pol |comp )[0-9.e-]+", l, perl = TRUE))[[1]])
check(grepl("weeks: 360", l) && all(r < 1e-9), "and on the unfiltered files")
cat("\nAll checks passed\n")
