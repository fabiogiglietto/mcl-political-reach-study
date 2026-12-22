# Offline test of breakpoint_sensitivity.R on simulated posts with planted breaks.
# Run from the repository root:  Rscript mock/run_mock_breakpoints.R
# Writes only under a temporary directory.
.libPaths(c("~/R/lib", .libPaths()))
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
set.seed(1)
dir <- tempfile("bp"); dir.create(dir); FIG_DIR <- dir
weeks <- seq(as.Date("2021-01-03"), by = 7, length.out = 256)
true <- as.Date(c("2022-01-02", "2023-04-30", "2024-12-01"))           # first weeks of the new regimes
lvl <- c(11, 10.2, 9.5, 10.4)[findInterval(as.numeric(weeks), as.numeric(c(weeks[1], true)))]
ar <- as.numeric(arima.sim(list(ar = .5), 256, sd = .12))
make <- function(g, K, off) { x <- expand.grid(week = weeks, a = seq_len(K), p = 1:3)
  mu <- (lvl + ar)[match(x$week, weeks)] + off + rnorm(K, 0, .4)[x$a]
  v <- exp(mu + rnorm(nrow(x), 0, .5))
  data.frame(week = x$week, main_list = g, surface.id = paste0(g, x$a), statistics.views = round(v),
             statistics.reaction_count = round(v * .03 * exp(rnorm(nrow(x), 0, .2))),
             statistics.share_count = round(v * .006 * exp(rnorm(nrow(x), 0, .2))),
             statistics.comment_count = round(v * .008 * exp(rnorm(nrow(x), 0, .2)))) }
posts <- rbind(make("MPs_Reelected", 60, 0), make("MPs_New", 30, -.2), make("Prominent_Politicians", 30, .1), make("Extremists", 20, -1))
agg <- aggregate(cbind(avg_views = statistics.views, avg_reactions = statistics.reaction_count,
  avg_shares = statistics.share_count, avg_comments = statistics.comment_count) ~ week + main_list, posts, mean)
saveRDS(posts, file.path(dir, "cleaned_posts_mock.rds")); saveRDS(agg, file.path(dir, "weekly_aggregation_mock.rds"))

COUNTRY <- "IT"; WEEKLY_FILE <- file.path(dir, "weekly_aggregation_mock.rds")
N_SPLIT <- 20L; N_BOOT <- 40L; N_SIM <- 40L
pdf(NULL)
gate <- tryCatch({ source("breakpoint_sensitivity.R"); "ran" }, error = conditionMessage)
check(grepl("does not reproduce the paper", gate), "the reproduction gate stops on series that are not the paper's")
EXPECT <- NULL
source("breakpoint_sensitivity.R")
check(all(abs(as.numeric(main$T - (true - 7))) <= 30), "planted breaks are recovered within 30 days")
check(all(vapply(METRICS, function(m) { a <- breakpoints(Y[, m] ~ 1, h = 25); identical(as.integer(a$breakpoints), bp_fit(Y[, m], 25, max_free(n, 25))$bic) }, TRUE)),
   "bp_fit equals strucchange without the cap too")
lw <- vapply(METRICS, function(m) { a <- breakpoints(Y[, m] ~ 1, h = 25); which.min(vapply(0:max_free(n, 25), function(j) AIC(a, breaks = j, k = .299 * log(n)^2.1), 0)) - 1 }, 0)
check(all(lw == vapply(METRICS, function(m) bp_fit(Y[, m], 25, max_free(n, 25))$k_lwz, 0)), "LWZ choice equals strucchange's")
check(all(rate(h) >= .8), "split-halves find the planted breaks")
check(length(list.files(dir, "png$")) == 3, "three figures written")
SEG_WEEKS <- c(38, 25, 12, 6); source("breakpoint_sensitivity.R")
check(MAIN == 38, "minimum segments can be set in weeks")
check(TRUE, paste("figures in", dir)); file.copy(list.files(dir, "png$", full.names = TRUE), Sys.getenv("FIG_OUT", tempdir()), overwrite = TRUE)
