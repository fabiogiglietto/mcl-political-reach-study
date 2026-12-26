# =============================================================================
# Meta's announced dates as fixed interventions (R3.9 analysis, plan_v2.md)
#
# Runs in the SRE, R kernel. Makes NO MCL calls and spends no budget. Prints
# coefficients, tests and dates only: nothing post-level, no Page names.
#
#   Part 1, politicians' weekly series (runs now):
#     1a. Confirmatory segmented regression: log weekly mean per metric on a
#         step at each of Meta's dates plus election-campaign dummies, with
#         Newey-West (HAC) standard errors. Joint HAC Wald test of the steps.
#     1b. Fit comparison (BIC): elections only / + Meta's dates / + the
#         paper's breaks / + data-driven breaks.
#     1c. Exploratory Bai-Perron with standard settings: log scale, election
#         effects removed, h = 0.15, at most 5 breaks, number chosen by LWZ
#         (BIC alongside); 95% CIs and whether they cover Meta's dates.
#   Part 2, comparative ITS (runs once collect_v2.R has written
#   comparison_weekly_{COUNTRY}.rds; skipped otherwise):
#     2a. Gap series g = log(politicians' mean views) - log(comparison mean
#         views): the same segmented regression on g. Platform-wide shocks
#         cancel; a step in g is specific to politics.
#     2b. Bai-Perron on g, same settings as 1c.
#   Part 3, robustness: 2a on own posts only (reshares excluded in both groups).
#   Part 4, sensitivity: the same steps at the paper's breakpoints (T1-T3).
#
# Inputs set in an earlier cell (defaults below): COUNTRY, WEEKLY_FILE,
# COMP_FILE, and optionally POL_GROUP (the politicians' main_list value;
# default MPs_Reelected, else MPs).
#
# WINDOW, Italy only: "paper" (3 Jan 2021 - 29 Nov 2025, settings as published) or
# "long" (from 5 Jan 2020, plan_it_v3.md; needs events_it.R in the same folder).
# Default: "long" if WEEKLY_FILE starts before 2021. The long window
#   - adds dummies for the 2020, 2025 and 2026 referendums and the 2021 crisis;
#   - adds a step when Meta stopped political ads in the EU, 6 Oct 2025;
#   - treats February 2021 as a placebo: it stays in the model, but the joint
#     test covers only the four policy dates from October 2021 and the reversal;
#   - uses minimum segments of 38 weeks, the paper's value, in Bai-Perron.
# BREAKS (optional): T1-T3 found on the long window, tested beside the paper's.
# =============================================================================

suppressMessages({library(dplyr); library(strucchange)})
options(width = 200)
if (!exists("COUNTRY")) COUNTRY <- "IT"
if (!exists("WEEKLY_FILE")) WEEKLY_FILE <- c(
  IT = "/home/jovyan/shared/itapol/final_dataset/cleaned_data/weekly_aggregation_20251226_095115.rds",
  BR = NA)[[COUNTRY]]
if (!exists("COMP_FILE")) COMP_FILE <- file.path("comparison_pages", COUNTRY, "collection",
                                                 paste0("comparison_weekly_", COUNTRY, ".rds"))

# --- Fixed in advance, per country -------------------------------------------
# Meta's announcements (config/italy_config.yaml, policy_timeline). Brazil was
# one of the first test countries named on 10 Feb 2021.
META <- list(
  IT = c(initial_tests = "2021-02-17", european_expansion = "2021-10-13",
         global_implementation = "2022-07-19", engagement_deemphasis = "2023-04-20",
         user_controls = "2024-09-04", reversal_announcement = "2025-01-07"),
  BR = c(initial_tests = "2021-02-10", european_expansion = "2021-10-13",
         global_implementation = "2022-07-19", engagement_deemphasis = "2023-04-20",
         user_controls = "2024-09-04", reversal_announcement = "2025-01-07"))
# Campaigns: official start to one week after the vote (main), and the
# config's wider windows as a robustness check.
ELECTIONS <- list(
  IT = list(main   = list(general_2022 = c("2022-08-01", "2022-10-01"), eu_2024 = c("2024-05-01", "2024-06-15")),
            config = list(general_2022 = c("2022-08-01", "2022-11-30"), eu_2024 = c("2024-05-01", "2024-06-30"))),
  BR = list(main   = list(general_2022 = c("2022-08-16", "2022-11-05"), municipal_2024 = c("2024-08-16", "2024-11-02"))))
PAPER <- list(IT = c(T1 = "2021-09-19", T2 = "2023-01-01", T3 = "2025-03-09"),
              BR = c(T1 = "2021-09-26", T2 = "2023-04-30", T3 = "2025-03-09"))
H_TRIM <- 0.15; MAX_BREAKS <- 5L; NOT_POLICY <- character(0)
stopifnot("COUNTRY must be IT or BR" = COUNTRY %in% names(META), "WEEKLY_FILE missing" = file.exists(WEEKLY_FILE))

# --- Helpers ------------------------------------------------------------------
wk_of <- function(x) { x <- as.Date(x); x - as.integer(format(x, "%w")) }   # Sunday week start
design <- function(week, dates, elections) {
  week <- as.Date(week)
  st <- lapply(dates, function(x) as.numeric(week >= wk_of(x)))
  ev <- lapply(elections, function(w) as.numeric(week >= wk_of(w[1]) & week <= as.Date(w[2])))
  m <- do.call(cbind, c(st, ev))
  if (is.null(m)) matrix(0, length(week), 0) else m
}
nw_vcov <- function(X, e, L) {                       # Newey-West, Bartlett weights
  n <- nrow(X); XtXi <- solve(crossprod(X)); u <- X * e; S <- crossprod(u)
  for (l in seq_len(L)) { G <- crossprod(u[(l + 1):n, , drop = FALSE], u[1:(n - l), , drop = FALSE])
    S <- S + (1 - l / (L + 1)) * (G + t(G)) }
  XtXi %*% S %*% XtXi
}
its_fit <- function(y, week, dates, elections) {
  ok <- is.finite(y); y <- y[ok]; week <- week[ok]
  X <- cbind(`(Intercept)` = 1, design(week, dates, elections))
  fit <- lm.fit(X, y); e <- fit$residuals; n <- length(y)
  L <- floor(4 * (n / 100)^(2 / 9)); V <- nw_vcov(X, e, L)
  b <- fit$coefficients; se <- sqrt(diag(V))
  k <- setdiff(names(dates), NOT_POLICY)
  wald_p <- if (length(k)) pchisq(drop(t(b[k]) %*% solve(V[k, k]) %*% b[k]), length(k), lower.tail = FALSE) else NA
  list(b = b, se = se, p = 2 * pnorm(-abs(b / se)), wald_p = wald_p,
       bic = n * log(sum(e^2) / n) + ncol(X) * log(n), ar1 = cor(e[-1], e[-n]), n = n, L = L)
}
fmt <- function(b, p) sprintf("%+5.0f%% (p=%.3f)", 100 * (exp(b) - 1), p)
bp_explore <- function(y, week, elections) {        # Bai-Perron on election-adjusted log series
  ok <- is.finite(y); y <- y[ok]; w <- as.Date(week[ok])
  r <- residuals(lm(y ~ design(w, character(0), elections)))
  bp <- breakpoints(r ~ 1, h = H_TRIM, breaks = MAX_BREAKS)
  n <- length(r); mx <- ncol(summary(bp)$RSS) - 1
  lwz <- sapply(0:mx, function(j) AIC(bp, breaks = j, k = 0.299 * log(n)^2.1))
  kb <- which.min(summary(bp)$RSS["BIC", ]) - 1; kl <- which.min(lwz) - 1
  out <- list(k_bic = kb, k_lwz = kl, dates = as.Date(character(0)), lo = NULL, hi = NULL)
  if (kl > 0) {
    br <- breakpoints(bp, breaks = kl)$breakpoints
    ci <- tryCatch(suppressWarnings(confint(bp, breaks = kl)$confint), error = function(e) NULL)
    out$dates <- w[br]
    if (!is.null(ci)) { out$lo <- w[pmax(1, ci[, 1])]; out$hi <- w[pmin(n, ci[, 3])] }
  }
  out
}
show_bp <- function(lbl, o, dates) {
  cover <- if (length(o$dates) && !is.null(o$lo))
    names(dates)[sapply(as.Date(dates), function(x) any(x >= o$lo & x <= o$hi))] else character(0)
  cat(sprintf("  %-10s breaks: LWZ %d, BIC %d | %s | CIs cover: %s\n", lbl, o$k_lwz, o$k_bic,
              if (length(o$dates)) paste0(o$dates, if (!is.null(o$lo)) paste0(" [", o$lo, ", ", o$hi, "]") else "", collapse = "  ") else "none",
              if (length(cover)) paste(cover, collapse = ", ") else "none"))
}

# --- Part 1: politicians ------------------------------------------------------
wk <- readRDS(WEEKLY_FILE)
cat("WEEKLY_FILE columns:", paste(names(wk), collapse = ", "), "\n")
# The group column is main_list (Italy) or sub_list (Brazil); a file with neither must be one group.
GROUP_COL <- intersect(c("main_list", "sub_list"), names(wk))[1]
if (is.na(GROUP_COL)) {
  if (anyDuplicated(as.Date(wk$week))) stop("WEEKLY_FILE has no main_list or sub_list column but several rows per week")
  wk$main_list <- "all"; GROUP_COL <- "main_list"
} else wk$main_list <- as.character(wk[[GROUP_COL]])
grps <- sort(unique(wk$main_list))
cat("groups (", GROUP_COL, "):", paste0('"', grps, '"', collapse = ", "), "\n")
reel <- grep("re-?ele(c)?t|reeleit", grps, ignore.case = TRUE, value = TRUE)
grp <- if (exists("POL_GROUP")) POL_GROUP else if (length(grps) == 1) grps else if (length(reel) == 1) reel else "MPs"
if (!grp %in% grps) stop("set POL_GROUP in the settings cell to one of: ", paste0('"', grps, '"', collapse = ", "),
                         " (the paper's discovery group, the re-elected legislators)")
d <- wk |> filter(main_list == grp) |> arrange(week)
if (anyDuplicated(as.Date(d$week))) stop("group ", grp, " has several rows per week in WEEKLY_FILE")
dates <- META[[COUNTRY]]; el <- ELECTIONS[[COUNTRY]]$main; el_wide <- ELECTIONS[[COUNTRY]]$config
win <- if (exists("WINDOW")) WINDOW else if (COUNTRY == "IT" && min(as.Date(d$week)) < as.Date("2021-01-03")) "long" else "paper"
stopifnot("WINDOW must be paper or long" = win %in% c("paper", "long"), "the long window is defined for Italy only" = win == "paper" || COUNTRY == "IT")
if (win == "long") {
  source("events_it.R")
  if (min(as.Date(d$week)) != WIN_LONG[1]) stop("the long window must start on ", WIN_LONG[1])
  d <- d[as.Date(d$week) <= WIN_LONG[2], ]; wks <- as.Date(d$week)
  if (length(wks) != as.integer(diff(range(wks))) / 7 + 1) stop("weeks are missing from WEEKLY_FILE")
  dates <- c(dates, eu_ads_end = EU_ADS_END); NOT_POLICY <- c(PLACEBO_IT, "eu_ads_end"); H_TRIM <- 38L
  el_wide <- modifyList(EVENTS_IT, el_wide); el <- EVENTS_IT
  seen <- function(x) Filter(function(w) any(wks >= wk_of(w[1]) & wks <= as.Date(w[2])), x)   # a file that ends earlier
  el <- seen(el); el_wide <- seen(el_wide); dates <- dates[wk_of(dates) <= max(wks)]
  cat("Long window. Placebo date:", PLACEBO_IT, "| joint tests on:", paste(setdiff(names(dates), NOT_POLICY), collapse = ", "),
      "\n  events:", paste(names(el), collapse = ", "), "\n")
} else if (COUNTRY == "IT") d <- d[as.Date(d$week) >= as.Date("2021-01-03") & as.Date(d$week) <= as.Date("2025-11-23"), ]
METRICS <- intersect(c("avg_views", "avg_reactions", "avg_shares", "avg_comments"), names(d))
stopifnot("WEEKLY_FILE has none of avg_views, avg_reactions, avg_shares, avg_comments" = length(METRICS) > 0)
cat("Country", COUNTRY, "| group", grp, "|", nrow(d), "weeks |", format(min(as.Date(d$week))), "to", format(max(as.Date(d$week))), "\n")

cat("\n1a. Step at each Meta date, % change in the weekly mean (HAC p). Elections as dummies.\n")
fits <- lapply(METRICS, function(m) its_fit(log(d[[m]]), d$week, dates, el)); names(fits) <- METRICS
terms <- c(names(dates), names(el))
tab <- sapply(fits, function(f) fmt(f$b[terms], f$p[terms])); rownames(tab) <- terms
colnames(tab) <- sub("avg_", "", METRICS); print(noquote(tab))
cat(paste0("  joint Wald (", if (length(NOT_POLICY)) "policy dates and reversal" else "all Meta steps", ") p:"), paste(sub("avg_", "", METRICS), signif(sapply(fits, `[[`, "wald_p"), 2), collapse = "  "),
    "| residual AR(1):", paste(round(sapply(fits, `[[`, "ar1"), 2), collapse = " "), "| NW lag", fits[[1]]$L, "\n")

cat("\n1b. Fit (BIC, lower is better), log scale, election dummies in every model.\n")
bic_tab <- sapply(METRICS, function(m) {
  y <- log(d[[m]]); o <- bp_explore(y, d$week, el)
  # a break at index i ends the old segment, so the new regime starts a week later
  dd <- setNames(as.character(o$dates + 7), sprintf("bp%d", seq_along(o$dates)))
  c(elections_only  = its_fit(y, d$week, character(0), el)$bic,
    meta_dates      = fits[[m]]$bic,
    paper_breaks    = its_fit(y, d$week, PAPER[[COUNTRY]], el)$bic,
    meta_plus_paper = its_fit(y, d$week, c(dates, PAPER[[COUNTRY]]), el)$bic,
    data_driven_lwz = if (length(dd)) its_fit(y, d$week, dd, el)$bic else NA)
})
colnames(bic_tab) <- sub("avg_", "", METRICS); print(round(bic_tab, 1))

if (!is.null(el_wide)) {
  cat("\n  Robustness, the config's wider election windows: Meta steps, % change (HAC p)\n")
  f2 <- lapply(METRICS, function(m) its_fit(log(d[[m]]), d$week, dates, el_wide))
  t2 <- sapply(f2, function(f) fmt(f$b[names(dates)], f$p[names(dates)])); rownames(t2) <- names(dates)
  colnames(t2) <- sub("avg_", "", METRICS); print(noquote(t2))
}

cat("\n1c. Exploratory Bai-Perron: log, elections removed, h =", H_TRIM, ", at most", MAX_BREAKS, "breaks\n")
for (m in METRICS) show_bp(sub("avg_", "", m), bp_explore(log(d[[m]]), d$week, el), dates)

# --- Part 2: comparative ITS on the gap series ---------------------------------
if (!file.exists(COMP_FILE)) {
  cat("\nPart 2 skipped:", COMP_FILE, "not found (run collect_v2.R first).\n")
} else {
  # Weight each group's mean by the posts that HAVE views: ~90% of comparison
  # reshares come back without views (15 Dec 2026), so weighting by n_posts
  # skews the weekly mean (up to 8x in 2022).
  cw <- readRDS(COMP_FILE)$weekly
  if (!"n_views" %in% names(cw)) cw$n_views <- cw$n_posts    # files written before 15 Dec 2026
  cw <- cw |> group_by(week) |>
    summarise(comp = weighted.mean(avg_views, n_views, na.rm = TRUE), comp_pages = sum(n_pages), .groups = "drop")
  gd <- d |> transmute(week = as.Date(week), pol = avg_views) |> inner_join(cw |> mutate(week = as.Date(week)), by = "week")
  cat("\n2. Comparative ITS, gap = log(politicians) - log(comparison), views,", nrow(gd), "common weeks\n")
  for (nm in c("pol", "comp")) {
    f <- its_fit(log(gd[[nm]]), gd$week, dates, el)
    cat(sprintf("  %-5s", nm), paste(names(dates), fmt(f$b[names(dates)], f$p[names(dates)]), collapse = " | "), "\n")
  }
  g <- log(gd$pol) - log(gd$comp); fg <- its_fit(g, gd$week, dates, el)
  cat("2a. gap  ", paste(names(dates), fmt(fg$b[names(dates)], fg$p[names(dates)]), collapse = " | "),
      "\n    joint Wald p", signif(fg$wald_p, 2), "| BIC Meta dates", round(fg$bic, 1),
      "vs paper breaks", round(its_fit(g, gd$week, PAPER[[COUNTRY]], el)$bic, 1), "\n")
  cat("2b. ")
  show_bp("gap", bp_explore(g, gd$week, el), dates)
}

# --- Part 3: own posts only (post_owner.id == surface.id), both groups ---------
# Reshares are 1% of politicians' posts and 16% of the comparison Pages' (Italy,
# 15 Dec 2026), and their views are missing (comparison) or imputed low
# (politicians), so the gap is re-estimated on each Page's own posts.
POL_POSTS <- sub("weekly_aggregation", "cleaned_posts", WEEKLY_FILE)
if (file.exists(COMP_FILE) && file.exists(POL_POSTS)) {
OUT_DIR <- dirname(COMP_FILE)   # comparison_posts_{COUNTRY}.rds sits beside the weekly file
posts <- readRDS(file.path(OUT_DIR, paste0("comparison_posts_", COUNTRY, ".rds"))) |>
  mutate(date = as.Date(ct, tz = "UTC"), week = date - as.integer(format(date, "%w")), main_list = "Comparison")
# same imputation path as collect_v2.R step F
if (!exists("impute_views") && file.exists("scripts/utils.R")) {
  ex <- parse("scripts/utils.R")
  want <- vapply(ex, \(e) is.call(e) && identical(e[[1]], as.name("<-")) &&
                   as.character(e[[2]])[1] %in% c("calculate_imputation_params", "impute_views"), TRUE)
  for (e in ex[want]) eval(e, envir = globalenv())
}
posts$views_imp <- if (exists("impute_views") && exists("calculate_imputation_params"))
  impute_views(posts$statistics.views, posts$main_list, calculate_imputation_params(posts, group_col = "main_list")) else posts$statistics.views
pp <- readRDS(POL_POSTS)
if (GROUP_COL %in% names(pp)) pp$main_list <- as.character(pp[[GROUP_COL]]) else pp$main_list <- grp
if (!grp %in% pp$main_list) stop("POL_POSTS has no rows for group ", grp, " in column ", GROUP_COL)
miss <- setdiff(c("week", "surface.id", "post_owner.id", "statistics.views"), names(pp))
if (length(miss)) stop("POL_POSTS lacks ", paste(miss, collapse = ", "), "; it has: ", paste(names(pp), collapse = ", "))
pp <- pp |>
  filter(main_list == grp) |> select(week, surface.id, post_owner.id, statistics.views) |>
  mutate(week = as.Date(week), own = !is.na(post_owner.id) & post_owner.id == surface.id)
invisible(gc())
pw <- pp |> group_by(week) |> summarise(pol_all = mean(statistics.views, na.rm = TRUE),
  pol_own = mean(statistics.views[own], na.rm = TRUE), pol_other = mean(!own), .groups = "drop")
cw2 <- posts |> mutate(week = as.Date(week), own = !is.na(post_owner.id) & post_owner.id == surface.id) |> group_by(week) |>
  summarise(comp_all = mean(views_imp, na.rm = TRUE), comp_own = mean(views_imp[own], na.rm = TRUE), comp_other = mean(!own), .groups = "drop")
g2 <- gd |> select(week, pol, comp) |> inner_join(pw, by = "week") |> inner_join(cw2, by = "week")
cat("\n3. Own posts only. weeks:", nrow(g2), "| rebuilt vs used series, max rel. diff: pol",
    signif(max(abs(g2$pol_all / g2$pol - 1)), 2), "comp", signif(max(abs(g2$comp_all / g2$comp - 1)), 2), "\n")
cat("share of posts by other accounts, by year:\n")
print(as.data.frame(g2 |> group_by(year = format(week, "%Y")) |> summarise(pol = round(mean(pol_other), 3), comp = round(mean(comp_other), 3))))
ratio <- function(v, o) round(mean(v[!o], na.rm = TRUE) / mean(v[o], na.rm = TRUE), 2)
cat("mean views, other-account / own posts: pol", ratio(pp$statistics.views, pp$own),
    "comp", ratio(posts$views_imp, !is.na(posts$post_owner.id) & posts$post_owner.id == posts$surface.id), "\n")
run_gap <- function(lbl, a, b) { g <- log(a) - log(b); f <- its_fit(g, g2$week, dates, el)
  cat(sprintf("  %-10s", lbl), paste(names(dates), fmt(f$b[names(dates)], f$p[names(dates)]), collapse = " | "), "| Wald p", signif(f$wald_p, 2), "\n") }
cat("Gap ITS, % change at Meta dates (HAC p):\n")
run_gap("all/all", g2$pol, g2$comp)
run_gap("own/own", g2$pol_own, g2$comp_own)
run_gap("all/own", g2$pol, g2$comp_own)
for (nm in c("pol_own", "comp_own")) { f <- its_fit(log(g2[[nm]]), g2$week, dates, el)
  cat(sprintf("  %-10s", nm), paste(names(dates), fmt(f$b[names(dates)], f$p[names(dates)]), collapse = " | "), "\n") }
show_bp("gap_own", bp_explore(log(g2$pol_own) - log(g2$comp_own), g2$week, el), dates)
}

# --- Part 4: sensitivity, steps at the paper's breakpoints ---------------------
# The paper's T1-T3 were found by breakpoint detection on the politicians' own
# series, so a step there is not a confirmatory test: report it as sensitivity.
# Needs gd (Part 2) and, for own posts, g2 (Part 3) from this session.
if (exists("gd")) {
  pb <- PAPER[[COUNTRY]]
  show_steps <- function(lbl, y, week) { f <- its_fit(y, week, pb, el)
    cat(sprintf("  %-9s", lbl), paste(names(pb), fmt(f$b[names(pb)], f$p[names(pb)]), collapse = " | "),
        "| Wald p", signif(f$wald_p, 2), "| BIC", round(f$bic, 1), "\n") }
  for (own_breaks in unique(c(FALSE, exists("BREAKS")))) {
  if (own_breaks) { stopifnot("BREAKS needs the names T1, T2, T3" = identical(names(BREAKS), c("T1", "T2", "T3"))); pb <- BREAKS }
  cat("\n4. Sensitivity: steps at the", if (own_breaks) "long window's" else "paper's", "breaks (", paste(names(pb), pb, collapse = ", "),
      "), % change in the weekly mean (HAC p). Elections as dummies.\n")
  show_steps("pol", log(gd$pol), gd$week); show_steps("comp", log(gd$comp), gd$week)
  show_steps("gap", log(gd$pol) - log(gd$comp), gd$week)
  if (exists("g2")) {
    show_steps("pol_own", log(g2$pol_own), g2$week); show_steps("comp_own", log(g2$comp_own), g2$week)
    show_steps("gap_own", log(g2$pol_own) - log(g2$comp_own), g2$week)
  }
  }
}
