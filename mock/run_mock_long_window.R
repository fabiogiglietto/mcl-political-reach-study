# Offline test of its_meta_dates.R and estimand_account.R on the long window
# (January 2020 - November 2026), on simulated posts with known steps.
# Run from the repository root:  Rscript mock/run_mock_long_window.R [weekly|account]
# Without an argument the two parts run in parallel.
# Writes only under a temporary directory.
.libPaths(c("~/R/lib", .libPaths())); suppressMessages(library(dplyr))
PART <- commandArgs(trailingOnly = TRUE)[1]
if (is.na(PART)) {
  st <- unlist(parallel::mclapply(c("weekly", "account"), function(p) { f <- tempfile()
    r <- system2("Rscript", c("mock/run_mock_long_window.R", p), stdout = f, stderr = f); cat(readLines(f), sep = "\n"); r }, mc.cores = 2))
  if (any(st != 0)) quit(status = 1)
  cat("\nBoth parts passed\n"); quit(status = 0)
}
stopifnot(PART %in% c("weekly", "account"))
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
u <- parse("scripts/utils.R")
for (e in u) if (is.call(e) && identical(e[[1]], as.name("<-")) &&
                 as.character(e[[2]])[1] %in% c("impute_views", "calculate_imputation_params")) eval(e)
set.seed(4); d <- tempfile("long"); dir.create(d)
weeks <- seq(as.Date("2020-01-05"), as.Date("2026-11-22"), 7); n <- length(weeks)
step <- function(from, x) x * (weeks >= as.Date(from)); bump <- function(a, b, x) x * (weeks >= as.Date(a) & weeks <= as.Date(b))
dev <- step("2021-10-10", log(.6)) + step("2025-01-05", log(1.8)) + step("2025-10-05", log(1.2)) +
  bump("2020-08-16", "2020-09-27", .6) + bump("2021-01-10", "2021-02-07", .7) + bump("2022-07-31", "2022-09-25", .5) + bump("2026-02-15", "2026-03-29", .6)
shock <- as.numeric(arima.sim(list(ar = .5), n, sd = .08))
mk <- function(g, K, off, dv) { x <- expand.grid(k = seq_len(K), t = seq_len(n), p = 1:3); fe <- rnorm(K, 0, .5)
  data.frame(week = weeks[x$t], main_list = g, surface.id = paste0(g, x$k), post_owner.id = paste0(g, x$k),
             statistics.views = round(exp(9 + off + fe[x$k] + shock[x$t] + dv[x$t] + rnorm(nrow(x), 0, .5)))) }
P <- mk("MPs_Reelected", 60, .3, dev); C <- mk("Page", 50, 0, 0 * dev)
C$ct <- as.POSIXct(C$week + 2, tz = "UTC") + 3600
save_as <- function(from, to, tag) { f <- file.path(d, tag); dir.create(f)
  p <- P[P$week >= from & P$week <= to, ]; x <- C[C$week >= from & C$week <= to, ]
  saveRDS(p, file.path(f, "cleaned_posts_m.rds")); saveRDS(x, file.path(f, "comparison_posts_IT.rds"))
  saveRDS(as.data.frame(p |> group_by(week, main_list) |> summarise(avg_views = mean(statistics.views), .groups = "drop")), file.path(f, "weekly_aggregation_m.rds"))
  saveRDS(list(weekly = x |> group_by(week) |> summarise(avg_views = mean(statistics.views), n_views = n(), n_posts = n(), n_pages = n_distinct(surface.id))),
          file.path(f, "comparison_weekly_IT.rds")); f }
run <- function(script, f, ...) { e <- list2env(modifyList(list(COUNTRY = "IT", B_DRAWS = 200L, impute_views = impute_views, calculate_imputation_params = calculate_imputation_params,
    WEEKLY_FILE = file.path(f, "weekly_aggregation_m.rds"), COMP_FILE = file.path(f, "comparison_weekly_IT.rds")), list(...)), parent = globalenv())
  e$out <- tryCatch(capture.output(sys.source(script, envir = e)), error = conditionMessage); e }
long <- save_as(weeks[1], weeks[n], "long"); paper <- save_as(as.Date("2021-01-03"), as.Date("2025-11-23"), "paper"); part <- save_as(weeks[1], as.Date("2025-11-23"), "part")

if (PART == "weekly") {
a <- run("its_meta_dates.R", long); b <- a$fg$b
check(a$win == "long" && nrow(a$d) == 360 && nrow(a$gd) == 360, "the long window is recognised from the file: 360 weeks")
near <- function(k, v, tol = .12) abs(b[[k]] - log(v)) < tol
check(near("european_expansion", .6) && near("reversal_announcement", 1.8) && near("eu_ads_end", 1.2), "steps of October 2021, January and October 2025 are recovered")
check(near("initial_tests", 1) && near("crisis_2021", exp(.7)) && near("ref_2020", exp(.6)) && near("ref_2026", exp(.6)), "the 2021 crisis goes to its own dummy, not to the February 2021 placebo")
z <- a$its_fit(log(a$gd$pol / a$gd$comp), a$gd$week, a$dates[!names(a$dates) %in% a$NOT_POLICY], a$el)
check(setequal(a$NOT_POLICY, c("initial_tests", "eu_ads_end")) && is.finite(a$fg$wald_p) && a$H_TRIM == 38L, "joint test without the placebo and the ads date; segments of 38 weeks")
b2 <- run("its_meta_dates.R", long, BREAKS = c(T1 = "2021-10-03", T2 = "2023-01-01", T3 = "2024-12-29"))$out
check(sum(grepl("^4. Sensitivity", b2)) == 2, "breaks of the long window are tested beside the paper's")
p1 <- run("its_meta_dates.R", paper); p2 <- run("its_meta_dates.R", long, WINDOW = "paper")
cut3 <- function(x) x$out[!grepl("^WEEKLY_FILE", x$out)]
check(p1$win == "paper" && identical(names(p1$el), c("general_2022", "eu_2024")) && identical(p1$fg$b, p2$fg$b), "WINDOW = paper on the long file gives the paper window's estimates")
h <- run("its_meta_dates.R", part)
check(h$win == "long" && !"ref_2026" %in% names(h$el) && all(is.finite(h$fg$b)), "a file that ends in November 2025 runs, without the 2026 referendum")
saveRDS(readRDS(file.path(part, "weekly_aggregation_m.rds"))[-40, ], file.path(part, "weekly_aggregation_m.rds"))
check(any(grepl("weeks are missing", run("its_meta_dates.R", part)$out)), "a missing week stops the script")

} else {
s <- run("estimand_account.R", long); r <- s$res[[1]]
check(identical(s$PHASE_CUTS$IT, c("2020-01-05", "2021-09-19", "2023-01-01", "2025-03-09", "2026-11-29")) && max(s$posts$week) == weeks[n], "account level: T0 from 2020, T3 to November 2026")
check(abs(r$ratio[r$phase == "T2"] - .6 / exp(mean(dev[weeks < as.Date("2021-09-19")]))) < .06, "account-level ratio at T2 recovers the planted loss")
v <- s$rob; g <- function(l, p) v$ratio[grepl(l, v$spec, fixed = TRUE) & v$phase == p]
quiet <- is.na(in_event(weeks)); m <- function(from, to, keep = TRUE) mean(dev[weeks >= as.Date(from) & weeks < as.Date(to) & keep])
want8 <- exp(m("2023-01-01", "2025-03-09", quiet) - m("2020-01-05", "2021-09-19", quiet))      # from the planted series
want9 <- exp(m("2025-03-09", "2025-10-05") - m("2020-01-05", "2021-09-19"))
check(abs(g("(viii)", "T2") - want8) < .05 && abs(g("(ix)", "T3") - want9) < .08 && length(g("(x)", "T1")) == 1, "rows without event weeks, before the ads stop, and with the paper's T0")
s2 <- run("estimand_account.R", long, BREAKS = c(T1 = "2021-10-10", T2 = "2023-01-01", T3 = "2025-01-05"))
check(s2$PHASE_CUTS$IT[2] == "2021-10-10" && s2$res[[1]]$ratio[1] != r$ratio[1], "phases follow the long window's breaks when given")
s3 <- run("estimand_account.R", paper); s4 <- run("estimand_account.R", long, WINDOW = "paper")
check(identical(s3$res, s4$res) && !any(grepl("viii", s3$rob$spec)), "WINDOW = paper gives the published phases")
}
cat("\nAll checks passed:", PART, "\n")
