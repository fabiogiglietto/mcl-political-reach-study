# =============================================================================
# Account-level estimand (R3.9, plan_v2.md "Analysis plan")
#
# Runs in the SRE, R kernel. Makes NO MCL calls and spends no budget. Prints
# aggregates only (group means, CIs, counts): nothing post-level, no Page names.
#
# For each account i and phase p in T1-T3:
#   d_ip = log(mean views per post in p) - log(mean views per post in T0)
#   Delta_p = mean(d_ip | politicians) - mean(d_ip | comparison), shown as exp(Delta_p)
# A difference-in-differences on log account-phase means: platform-wide shocks
# that hit both groups equally cancel. Headline: Delta_T2 on own posts.
#
# Test: 95% percentile bootstrap CI, B_DRAWS draws. Politicians resampled by
# account; comparison Pages by family, then by Page within family. A Welch
# t-test and a Page-level bootstrap (no family stage) are shown alongside.
#
# Robustness (plan_v2.md): all posts instead of own posts; (i) video and
# non-video posts; (ii) politicians restricted to Pages; (iii) without the
# activity filter; (iv) median instead of mean; (v) without the top 10% of
# comparison Pages by 2020 pageviews; (vii) without Pages that ran political
# ads. (vi), the political-term dictionary, needs post text and is not here.
#
# Inputs set in an earlier cell (as for its_meta_dates.R): COUNTRY,
# WEEKLY_FILE (the politicians' cleaned_posts file sits beside it), COMP_FILE,
# optionally POL_GROUP; for the family bootstrap, RANK_USERNAMES and
# RANK_FAMILY (data/frame/rank_{COUNTRY}.R) and the discovery file pages.rds
# beside COMP_FILE or one folder up. The imputation functions from
# scripts/utils.R must be defined in an earlier cell, as for collect_v2.R.
#
# WINDOW, Italy only: "paper" or "long" (T0 from 5 Jan 2020, T3 to 28 Nov 2026;
# needs events_it.R in the same folder). Default: "long" if the posts start
# before 2021. BREAKS: c(T1 =, T2 =, T3 =) from the breakpoint tests on the long
# window; without it the phases are cut at the paper's dates. The long window adds
# rows without campaign and event weeks, with T3 ending before Meta stopped
# political ads in the EU, and with T0 from January 2021.
# =============================================================================

suppressMessages(library(dplyr))
options(width = 200)
if (!exists("COUNTRY")) COUNTRY <- "BR"
if (!exists("B_DRAWS")) B_DRAWS <- 10000L
PHASE_CUTS <- list(BR = c("2021-01-03", "2021-09-26", "2023-04-30", "2025-03-09", "2025-12-28"),
                   IT = c("2021-01-03", "2021-09-19", "2023-01-01", "2025-03-09", "2025-11-30"))
stopifnot("COUNTRY must be IT or BR" = COUNTRY %in% names(PHASE_CUTS),
          "WEEKLY_FILE missing" = exists("WEEKLY_FILE") && file.exists(WEEKLY_FILE),
          "COMP_FILE missing" = exists("COMP_FILE") && file.exists(COMP_FILE))
if (!(exists("impute_views") && exists("calculate_imputation_params")))
  stop("Imputation functions missing: run the cell with calculate_imputation_params() and impute_views() first")
phase_of <- function(w) cut(as.Date(w), breaks = as.Date(PHASE_CUTS[[COUNTRY]]),
                            labels = c("T0", "T1", "T2", "T3"), right = FALSE)
is_video <- function(x) grepl("video|reel", tolower(x))

# --- Politicians: the same group as its_meta_dates.R ---------------------------
POL_POSTS <- sub("weekly_aggregation", "cleaned_posts", WEEKLY_FILE)
stopifnot("cleaned_posts file not found beside WEEKLY_FILE" = file.exists(POL_POSTS))
wk <- readRDS(WEEKLY_FILE)
GROUP_COL <- intersect(c("main_list", "sub_list"), names(wk))[1]
grps <- if (is.na(GROUP_COL)) "all" else sort(unique(as.character(wk[[GROUP_COL]])))
reel <- grep("re-?ele(c)?t|reeleit", grps, ignore.case = TRUE, value = TRUE)
grp <- if (exists("POL_GROUP")) POL_GROUP else if (length(grps) == 1) grps else if (length(reel) == 1) reel else "MPs"
if (!grp %in% grps) stop("set POL_GROUP to one of: ", paste0('"', grps, '"', collapse = ", "))
rm(wk)

pp <- readRDS(POL_POSTS)
need <- c("week", "surface.id", "post_owner.id", "statistics.views")
if (length(miss <- setdiff(need, names(pp)))) stop("POL_POSTS lacks ", paste(miss, collapse = ", "))
if (!is.na(GROUP_COL) && GROUP_COL %in% names(pp)) pp <- pp[as.character(pp[[GROUP_COL]]) == grp, ]
TYPE_COL <- intersect(c("surface.type", "surface_type"), names(pp))[1]
pol <- tibble(id = as.character(pp$surface.id), week = as.Date(pp$week),
              own = !is.na(pp$post_owner.id) & pp$post_owner.id == pp$surface.id,
              views = pp$statistics.views,                    # already imputed by the paper's pipeline
              video = if ("content_type" %in% names(pp)) is_video(pp$content_type) else NA,
              is_page = if (!is.na(TYPE_COL)) tolower(pp[[TYPE_COL]]) == "page" else NA,
              group = "pol")
rm(pp); invisible(gc())

win <- if (exists("WINDOW")) WINDOW else if (COUNTRY == "IT" && min(pol$week) < as.Date("2021-01-03")) "long" else "paper"
stopifnot("WINDOW must be paper or long" = win %in% c("paper", "long"), "the long window is defined for Italy only" = win == "paper" || COUNTRY == "IT")
if (win == "long") {
  source("events_it.R")
  if (min(pol$week) != WIN_LONG[1]) stop("the long window must start on ", WIN_LONG[1])
  if (exists("BREAKS")) stopifnot("BREAKS needs the names T1, T2, T3" = identical(names(BREAKS), c("T1", "T2", "T3")))
  PHASE_CUTS$IT <- c(as.character(WIN_LONG[1]), if (exists("BREAKS")) unname(as.character(BREAKS)) else PHASE_CUTS$IT[2:4], as.character(WIN_LONG[2] + 7))
  cat("Long window, phases cut at", if (exists("BREAKS")) "its own" else "the paper's", "breakpoints:", paste(PHASE_CUTS$IT, collapse = ", "),
      "| last week", format(max(pol$week)), "\n")
}

# --- Comparison Pages: own collection, the paper's imputation -------------------
OUT_DIR <- dirname(COMP_FILE)
cp <- readRDS(file.path(OUT_DIR, paste0("comparison_posts_", COUNTRY, ".rds")))
cp$main_list <- "Comparison"
cp$views_imp <- impute_views(cp$statistics.views, cp$main_list,
                             calculate_imputation_params(cp, group_col = "main_list"))
date <- as.Date(cp$ct, tz = "UTC")
comp <- tibble(id = as.character(cp$surface.id), week = date - as.integer(format(date, "%w")),
               own = !is.na(cp$post_owner.id) & cp$post_owner.id == cp$surface.id,
               views = cp$views_imp,
               video = if ("content_type" %in% names(cp)) is_video(cp$content_type) else NA,
               is_page = TRUE, group = "comp")
rm(cp, date); invisible(gc())

# Family, 2020 pageview rank and political-ads flag per comparison Page
pf <- c(file.path(OUT_DIR, "pages.rds"), file.path(dirname(OUT_DIR), "pages.rds"))
pf <- pf[file.exists(pf)][1]
meta <- tibble(id = unique(comp$id), family = NA_character_, wiki_rank = NA_real_, political_ads = NA)
if (!is.na(pf)) {
  pg <- readRDS(pf)$pages
  pg <- tibble(id = as.character(pg$id),
               username_l = tolower(if ("username" %in% names(pg)) pg$username else NA_character_),
               political_ads = if ("page_transparency.has_run_political_ads" %in% names(pg))
                 as.logical(pg$page_transparency.has_run_political_ads) else NA)
  if (exists("RANK_USERNAMES") && exists("RANK_FAMILY")) {
    rk <- tibble(username_l = tolower(RANK_USERNAMES), wiki_rank = seq_along(RANK_USERNAMES),
                 family = RANK_FAMILY) |> distinct(username_l, .keep_all = TRUE)
    pg <- left_join(pg, rk, by = "username_l")
  } else pg <- mutate(pg, family = NA_character_, wiki_rank = NA_real_)
  meta <- tibble(id = unique(comp$id)) |> left_join(distinct(pg, id, .keep_all = TRUE), by = "id") |>
    select(id, family, wiki_rank, political_ads)
}
HAVE_FAMILY <- all(!is.na(meta$family))
cat("Country", COUNTRY, "| politicians:", grp, "|", n_distinct(pol$id), "accounts,", nrow(pol), "posts",
    "| comparison:", n_distinct(comp$id), "Pages,", nrow(comp), "posts\n")
cat("Families known for", sum(!is.na(meta$family)), "of", nrow(meta), "comparison Pages",
    if (HAVE_FAMILY) paste0("(", paste(names(table(meta$family)), table(meta$family), sep = " ", collapse = ", "), ")")
    else "- family bootstrap skipped (define RANK_USERNAMES/RANK_FAMILY; pages.rds needed)", "\n")
cat("Political-ads flag known for", sum(!is.na(meta$political_ads)), "Pages;",
    sum(meta$political_ads %in% TRUE), "have run political or social-issue ads\n")

posts <- bind_rows(pol, comp) |>
  mutate(phase = phase_of(week)) |> filter(!is.na(phase), !is.na(views))
rm(pol, comp); invisible(gc())
active_ids <- posts |> group_by(id) |> summarise(k = n_distinct(phase)) |> filter(k == 4) |> pull(id)

# --- Estimand ------------------------------------------------------------------
# d_ip per account and phase from a post subset; accounts need posts in T0 and p.
account_d <- function(x, stat = mean, active_only = TRUE) {
  if (active_only) x <- filter(x, id %in% active_ids)
  m <- x |> group_by(group, id, phase) |> summarise(v = stat(views), .groups = "drop") |>
    filter(v > 0)
  m |> filter(phase != "T0") |>
    inner_join(m |> filter(phase == "T0") |> select(group, id, v0 = v), by = c("group", "id")) |>
    transmute(group, id, phase, d = log(v) - log(v0))
}
ci_pct <- function(x) quantile(x, c(.025, .975), na.rm = TRUE, names = FALSE)
boot_delta <- function(dp, dc, fam, B = B_DRAWS) {
  # Politicians by account; comparison by family then Page within family (fam = NULL: by Page)
  np <- length(dp); mp <- colMeans(matrix(dp[sample.int(np, np * B, TRUE)], np))
  if (is.null(fam)) {
    nc <- length(dc); mc <- colMeans(matrix(dc[sample.int(nc, nc * B, TRUE)], nc))
  } else {
    by_f <- split(dc, fam); K <- length(by_f)
    mc <- vapply(seq_len(B), function(b) {
      v <- unlist(lapply(by_f[sample.int(K, K, TRUE)], function(z) z[sample.int(length(z), length(z), TRUE)]))
      mean(v)
    }, numeric(1))
  }
  mp - mc
}
pct <- function(x) sprintf("%+.0f%%", 100 * (exp(x) - 1))
estimate <- function(label, x, stat = mean, active_only = TRUE, keep_comp = NULL, phases = c("T1", "T2", "T3")) {
  d <- account_d(x, stat, active_only)
  if (!is.null(keep_comp)) d <- filter(d, group == "pol" | id %in% keep_comp)
  set.seed(20261216)
  rows <- lapply(phases, function(p) {
    dp <- d$d[d$group == "pol" & d$phase == p]; dcs <- d[d$group == "comp" & d$phase == p, ]
    dc <- dcs$d
    if (length(dp) < 2 || length(dc) < 2) return(NULL)
    D <- mean(dp) - mean(dc)
    fam <- if (HAVE_FAMILY) meta$family[match(dcs$id, meta$id)] else NULL
    ci_f <- if (!is.null(fam)) ci_pct(boot_delta(dp, dc, fam)) else c(NA, NA)
    ci_p <- ci_pct(boot_delta(dp, dc, NULL))
    data.frame(spec = label, phase = p, n_pol = length(dp), n_comp = length(dc),
               pol = pct(mean(dp)), comp = pct(mean(dc)),
               ratio = round(exp(D), 2),
               CI_family = if (is.na(ci_f[1])) "-" else sprintf("[%.2f, %.2f]", exp(ci_f[1]), exp(ci_f[2])),
               CI_page = sprintf("[%.2f, %.2f]", exp(ci_p[1]), exp(ci_p[2])),
               welch_p = signif(t.test(dp, dc)$p.value, 2),
               sd_pol = round(sd(dp), 2), sd_comp = round(sd(dc), 2))
  })
  do.call(rbind, rows)
}

own <- filter(posts, own)
cat("\nAccounts active in all four phases (the paper's filter): politicians",
    n_distinct(posts$id[posts$group == "pol" & posts$id %in% active_ids]), "| comparison",
    n_distinct(posts$id[posts$group == "comp" & posts$id %in% active_ids]), "\n")
t0 <- own |> filter(phase == "T0", id %in% active_ids) |> group_by(group, id) |>
  summarise(m = mean(views), n = n(), .groups = "drop") |> group_by(group) |>
  summarise(accounts = n(), median_T0_mean_views = round(median(m)), median_T0_posts = median(n))
cat("T0 size, own posts (review S4):\n"); print(as.data.frame(t0))

cat("\nAccount-level estimand. pol / comp = mean change from T0 (exp of the mean log change);",
    "ratio = exp(Delta), politicians relative to comparison; 95% bootstrap CIs,", B_DRAWS, "draws.\n")
res <- list(estimate("own posts (MAIN)", own))
cat("\nMain specification:\n"); print(res[[1]], row.names = FALSE)

cat("\nRobustness (each row is a full re-estimate):\n")
rob <- list(
  estimate("all posts", posts),
  if (any(!is.na(own$video))) estimate("(i) own, video", filter(own, video %in% TRUE)),
  if (any(!is.na(own$video))) estimate("(i) own, non-video", filter(own, video %in% FALSE)),
  if (any(!is.na(own$is_page[own$group == "pol"]))) estimate("(ii) own, pol. Pages only", filter(own, is_page %in% TRUE)),
  estimate("(iii) own, no activity filter", own, active_only = FALSE),
  estimate("(iv) own, median views", own, stat = median),
  if (any(!is.na(meta$wiki_rank))) estimate("(v) own, w/o top 10% pageviews", own,
     keep_comp = meta$id[!is.na(meta$wiki_rank) & meta$wiki_rank > quantile(meta$wiki_rank, .1, na.rm = TRUE)]),
  if (any(!is.na(meta$political_ads))) estimate("(vii) own, w/o political-ads Pages", own,
     keep_comp = meta$id[meta$political_ads %in% FALSE]),
  if (win == "long") estimate("(viii) own, w/o campaign and event weeks", filter(own, is.na(in_event(week)))),
  if (win == "long") estimate("(ix) own, T3 before the EU ads stop", filter(own, week < wk_of(EU_ADS_END))),
  if (win == "long") estimate("(x) own, T0 from January 2021", filter(own, week >= WIN_PAPER[1])))
rob <- do.call(rbind, Filter(Negate(is.null), rob))
print(rob, row.names = FALSE)
skipped <- c(if (all(is.na(own$video))) "(i) no content_type column",
             if (all(is.na(own$is_page[own$group == "pol"]))) "(ii) no surface.type column in the politicians' file",
             if (all(is.na(meta$wiki_rank))) "(v) no pageview rank",
             if (all(is.na(meta$political_ads))) "(vii) no political-ads flag",
             "(vi) needs post text: not run here")
cat("Not run:", paste(skipped, collapse = "; "), "\n")
cat("Reading: ratio < 1 with a CI below 1 means politicians lost more reach than the comparison Pages",
    "relative to their own T0. T3 carries the retrieval-age caveat (review S5).\n")
