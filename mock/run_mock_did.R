# Offline test of did_account.R on simulated posts: an effect that should be
# found, a null, and a steady decline with no policy effect (pre-trend).
# Run from the repository root:  Rscript mock/run_mock_did.R [effect|window|null|trend|language]
# Without an argument the five parts run in parallel, one thread each.
# Writes only under a temporary directory.
.libPaths(c("~/R/lib", .libPaths()))
PART <- commandArgs(trailingOnly = TRUE)[1]; PARTS <- c("effect", "window", "null", "trend", "language")
if (is.na(PART)) {
  logs <- file.path(tempdir(), paste0(PARTS, ".log"))
  st <- unlist(parallel::mclapply(seq_along(PARTS), function(i)
    system2("Rscript", c("mock/run_mock_did.R", PARTS[i]), stdout = logs[i], stderr = logs[i]), mc.cores = 5))
  for (l in logs) cat(grep("^(PASS|FAIL|Error|####)", readLines(l), value = TRUE), sep = "\n")
  if (any(st != 0)) { cat("\nFAILED:", PARTS[st != 0], "\n"); quit(status = 1) }
  cat("\nAll five parts passed\n"); quit(status = 0)
}
stopifnot(PART %in% PARTS)
suppressMessages({library(dplyr); library(fixest)}); setFixest_nthreads(1)
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
u <- parse("scripts/utils.R")                    # only the two imputation functions
for (e in u) if (is.call(e) && identical(e[[1]], as.name("<-")) &&
                 as.character(e[[2]])[1] %in% c("impute_views", "calculate_imputation_params")) eval(e)
dir <- tempfile("did"); dir.create(dir); FIG_DIR <- dir
weeks <- seq(as.Date("2020-01-05"), as.Date("2026-11-22"), by = 7)
FAM6 <- c("sport", "music", "screen", "brand", "culture", "entertainment")
sim <- function(gap, seed, en_growth = 1) {                     # gap(week) = politicians' log deviation from the Pages
  set.seed(seed); n <- length(weeks)
  shock <- cumsum(rnorm(n, 0, .04))              # platform-wide, hits both groups
  mk <- function(g, K, off, dev) { x <- expand.grid(k = seq_len(K), t = seq_len(n), p = 1:2)
    fe <- rnorm(K, 0, 1); start <- ifelse(runif(K) < .15, sample(60:200, K, TRUE), 1)   # late entrants
    x <- x[x$t >= start[x$k] & runif(nrow(x)) < .8, ]
    acc <- matrix(rnorm(K * 28, 0, .25), K)      # persistent account shocks
    x$v <- round(exp(8.5 + off + fe[x$k] + acc[cbind(x$k, ceiling(x$t / 13))] + shock[x$t] + dev[x$t] + rnorm(nrow(x), 0, .8)))
    x$v[x$v < 100] <- NA
    x$sid <- paste0(g, x$k); x$own <- ifelse(runif(nrow(x)) < .9, x$sid, "other"); x$week <- weeks[x$t]; x$g <- g; x }
  dv <- gap(weeks)
  p <- bind_rows(mk("MPs_Reelected", 90, .3, dv), mk("Extremists", 40, -.3, dv))
  p$v[is.na(p$v)] <- 50                          # the paper's file is already imputed
  saveRDS(data.frame(week = p$week, main_list = p$g, surface.id = p$sid, post_owner.id = p$own, statistics.views = p$v),
          file.path(dir, "cleaned_posts_mock.rds"))
  q <- mk("page", 72, 0, 0 * dv)
  EN <- as.integer(sub("page", "", q$sid)) <= 8     # 8 of 72 Pages write in English
  q$v <- ifelse(EN & q$week >= as.Date("2025-01-05"), q$v * en_growth, q$v)
  txt <- ifelse(EN, "Thank you to all of the fans who came to the show with us this evening https://x.it/di",
                "Grazie a tutti per la splendida serata, il concerto di ieri è stato anche più bello del previsto #the")
  saveRDS(data.frame(text = txt, ct = as.POSIXct(q$week + 2, tz = "UTC") + 3600, surface.id = q$sid, post_owner.id = q$own, statistics.views = q$v),
          file.path(dir, "comparison_posts_IT.rds"))
  id <- paste0("page", 1:72)
  saveRDS(list(pages = data.frame(id = id, username = toupper(id), page_transparency.has_run_political_ads = 1:72 %% 6 == 0)),
          file.path(dir, "pages.rds"))
}
RANK_USERNAMES <- paste0("page", 1:72); RANK_FAMILY <- rep(FAM6, 12)
WEEKLY_FILE <- file.path(dir, "weekly_aggregation_mock.rds"); saveRDS(1, WEEKLY_FILE)
COMP_FILE <- file.path(dir, "comparison_weekly_IT.rds"); N_PERM <- 99L
pol_per <- function(w) w >= as.Date("2021-10-10") & w < as.Date("2025-01-05")
camp <- function(w) .5 * (w >= as.Date("2022-07-31") & w <= as.Date("2022-10-01"))

if (PART == "effect") {
cat("\n######## 1. planted effect: -35% in the policy period, full recovery\n")
sim(function(w) log(.65) * pol_per(w) + camp(w), 1); source("did_account.R"); r1 <- did
in_ci <- function(h, v) abs(h[["est"]] - v) < 2.6 * h[["se"]]
check(in_ci(r1$h1, log(.65)) && r1$h1[["p"]] < .001, "H1 recovers the planted loss")
check(in_ci(r1$h2, -log(.65)) && r1$h2[["p"]] < .001, "H2 recovers the planted rise")
check(length(wks) == 360 && identical(as.numeric(table(X$q[!duplicated(X$week)])), c(14, rep(13, 26), 8)), "360 weeks; quarters of 13 weeks, first 14, last 8")
check(all(r1$breakdown$breakdown_M[c(1, 3)] > 0), "breakdown values are positive for a real effect")
check(r1$verdict == "A HOLDS" && r1$size_ratio < .5, "verdict: A holds, size rule passed")
check(nrow(r1$families) == 6 && all(r1$families$e1 > r1$main$e1), "no non-political family falls as much")
check(all(c("campaign weeks removed", "without Pages with political ads") %in% r1$robustness$spec), "robustness rows present")
check(file.exists(file.path(dir, "figC1_event_study_IT.png")), "figure written")
if (nzchar(Sys.getenv("FIG_OUT"))) file.copy(file.path(dir, "figC1_event_study_IT.png"), Sys.getenv("FIG_OUT"), overwrite = TRUE)
k <- filter(X, id %in% unique(X$id)[c(1:20, 100:120)])       # against plain lm with dummies
a <- coef(feols(y ~ b_policy + b_post | id + week, k, weights = ~w)); b <- coef(lm(y ~ b_policy + b_post + id + factor(week), k, weights = w))
check(max(abs(a - b[names(a)])) < 1e-6, "fixest equals lm with explicit dummies")
}
if (PART == "window") {
cat("\n######## 1b. the paper's window and the audit\n")
sim(function(w) log(.65) * pol_per(w) + camp(w), 1)
DROP_IDS <- paste0("page", 1:3); N_PERM <- 9L; WIN <- as.Date(c("2021-01-03", "2025-11-23"))
pf0 <- file.path(dir, "cleaned_posts_mock.rds"); cf0 <- file.path(dir, "comparison_posts_IT.rds")
lose <- function(f, any_missing = TRUE) { z <- readRDS(f); n <- nrow(z); z$statistics.share_count <- z$statistics.comment_count <- 1; v <- z$statistics.views
  z$statistics.reaction_count <- ifelse(any_missing & !is.na(v) & v > quantile(v, .95, na.rm = TRUE) & seq_len(n) %% 2 == 0, NA, 10); saveRDS(z, f); z }
pz <- lose(pf0, FALSE); cz <- lose(cf0)
check(inherits(try(source("did_account.R"), silent = TRUE), "try-error"), "refuses two files that follow different rules")
pz <- lose(pf0); source("did_account.R"); d1 <- did
u <- d1$robustness[grepl("paper's rule", d1$robustness$spec), ]
check(nrow(u) == 1 && u$n_comp == 69 && u$e1 != d1$main$e1 && !is.null(d1$paper_rule), "the check under the paper's rule is reported")
saveRDS(pz[!is.na(pz$statistics.reaction_count), ], pf0); saveRDS(cz[!is.na(cz$statistics.reaction_count), ], cf0); source("did_account.R")
check(abs(did$main$e1 - u$e1) < 1e-9 && abs(did$main$e2 - u$e2) < 1e-9, "and equals a run on files without those posts")
check(!any(grepl("paper's rule", did$robustness$spec)), "no such row when no post lacks counts")
check(length(wks) == 256 && did$main$n_comp == 69, "runs on the paper's window; audited-out Pages are dropped")
}
if (PART == "null") {
cat("\n######## 2. null\n")
sim(function(w) camp(w), 2); source("did_account.R")
check(did$verdict != "A HOLDS" && abs(did$h1[["est"]]) < .15, "null: no attribution")

}
if (PART == "trend") {
cat("\n######## 3. steady decline of politicians, then a rebound, no step at the policy date\n")
sim(function(w) -.0035 * pmin(as.numeric(w - weeks[1]) / 7, 261) + .5 * (w >= as.Date("2025-01-05")), 3); source("did_account.R")
check(did$h1[["p"]] < .05 && did$h2[["p"]] < .05 && !did$checks[["size_rule"]] && did$verdict != "A HOLDS", "the size rule catches a pre-trend although H1 and H2 look significant")
check(!did$old_rule && did$pretrend_p < .05, "the replaced significance rule is still reported")
check(did$breakdown$breakdown_M[2] < 1, "H1 does not survive a violation as large as the pre-trend")
}
if (PART == "language") {
cat("\n######## 4. as 1, but the English Pages triple their views at the reversal\n")
sim(function(w) log(.65) * pol_per(w) + camp(w), 1, en_growth = 3); N_PERM <- 9L; source("did_account.R"); it <- did$robustness[did$robustness$spec == "Italian-language Pages only", ]
z <- readRDS(file.path(dir, "comparison_posts_IT.rds")); z <- z[z$post_owner.id == z$surface.id & as.Date(z$ct) < as.Date("2021-10-10"), ]
n0 <- table(factor(z$surface.id, id <- paste0("page", 1:72)))         # late entrants have no posts to judge
want <- setNames(ifelse(n0 < 20, "unknown", ifelse(1:72 <= 8, "other", "Italian")), id)
print(table(want)); check(all(as.character(want[meta$id]) == meta$language), "every Page gets its language, late entrants are unknown")
check(it$n_comp == sum(want == "Italian") && it$n_pol == did$main$n_pol, "the check keeps the Italian Pages only and drops no politician")
check(abs(it$e2 + log(.65)) < abs(did$main$e2 + log(.65)) && abs(it$e2 + log(.65)) < .12, "it removes the bias from the English Pages' growth")
check(did$italian[["holds"]] == 1, "H1, H2 and the size rule are reported for the Italian Pages")
}
cat("\nPart", PART, "passed\n")
