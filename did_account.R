# =============================================================================
# Causal test A: account-level difference-in-differences (plan_it_v3.md)
#
# Runs in the SRE, R kernel. Makes NO MCL calls and spends no budget. Prints
# aggregates only: coefficients, tests, counts. No post, account or Page names.
#
#   y_it = log(mean views per own post of account i in week t)
#   y_it = account FE + week FE + b1 * politician x policy period
#          + b2 * politician x post-reversal + politician x campaign terms + e
#   H1: b1 < 0          (politicians lose relative reach in the policy period)
#   H2: b2 - b1 > 0     (and regain it after the January 2025 reversal)
# Both tests two-sided at .05. Rows are weighted by 1 / (weeks of the account),
# so every account counts the same. Standard errors clustered by account.
#
# Two groups and one date per change: the timing is the same for all treated
# accounts, so the known problems of staggered two-way FE do not arise. What
# account clustering does NOT cover is a shock common to all politicians: in
# simulations, common swings of 10% (AR .9) make H1 or H2 "significant" in 44-49%
# of series with no effect. The pre-trend and placebo tests and the
# Rambachan-Roth bounds guard against that; the p-values of H1 and H2 do not.
# Driscoll-Kraay errors were tried and dropped (31-34% false positives with no
# common shock at all).
#
# "Quarter" = 13 weeks counted from 10 October 2021. The policy period is
# then exactly 13 quarters, so no quarter straddles a change of period.
#
# Inputs set in an earlier cell (as for estimand_account.R): WEEKLY_FILE (the
# cleaned_posts file sits beside it), COMP_FILE (comparison_posts_IT.rds beside
# it, pages.rds beside or one folder up), RANK_USERNAMES and RANK_FAMILY for
# the family test. page_language.R must be in the same folder.
# scripts/utils.R's imputation functions must be defined. Posts whose reaction,
# share or comment count is missing are kept in both groups; if there are any, the
# main contrast is repeated with the paper's rule, which removes them.
# Optional: DROP_IDS (Pages both coders flagged), N_PERM, FIG_DIR, OUT_FILE.
# =============================================================================
suppressMessages({library(dplyr); library(fixest); library(ggplot2)})
options(width = 200); setFixest_notes(FALSE)
if (!exists("N_PERM")) N_PERM <- 999L
if (!exists("FIG_DIR")) FIG_DIR <- "."
if (!exists("DROP_IDS")) DROP_IDS <- character(0)
if (!exists("MAIN_GROUP")) MAIN_GROUP <- "MPs_Reelected"
if (!exists("WIN")) WIN <- as.Date(c("2020-01-05", "2026-11-22"))      # first and last week start
stopifnot("WEEKLY_FILE missing" = exists("WEEKLY_FILE") && file.exists(WEEKLY_FILE),
          "COMP_FILE missing" = exists("COMP_FILE"),
          "imputation functions missing: source scripts/utils.R first" =
            exists("impute_views") && exists("calculate_imputation_params"))
say <- function(...) cat(..., "\n", sep = "")

source("page_language.R")

# --- Fixed in advance ----------------------------------------------------------
POLICY <- as.Date("2021-10-10"); REVERSAL <- as.Date("2025-01-05")
EU_ADS <- as.Date("2025-10-05")                                        # week Meta stopped EU political ads
FEB21  <- as.Date("2021-02-14")                                        # week of the first tests: placebo for Italy
wk_of <- function(x) { x <- as.Date(x); x - as.integer(format(x, "%w")) }
# Elections as in its_meta_dates.R; referendums from 30 days before to a week after the vote
EVENTS <- list(ref_2020 = c("2020-08-21", "2020-09-28"), crisis_2021 = c("2021-01-13", "2021-02-13"),
               general_2022 = c("2022-08-01", "2022-10-01"), eu_2024 = c("2024-05-01", "2024-06-15"),
               ref_2025 = c("2025-05-09", "2025-06-16"), ref_2026 = c("2026-02-20", "2026-03-30"))
ev_name <- function(w) { out <- rep(NA_character_, length(w))
  for (e in names(EVENTS)) out[w >= wk_of(EVENTS[[e]][1]) & w <= as.Date(EVENTS[[e]][2])] <- e
  out }
q_of <- function(w) floor(as.numeric(w - POLICY) / 91)
q_start <- function(q) POLICY + 91 * q

# --- Data: account x week --------------------------------------------------------
to_weeks <- function(id, week, views, group) {
  x <- tibble(id = as.character(id), week = as.Date(week), views = views, group = group) |>
    filter(week >= WIN[1], week <= WIN[2], !is.na(views))
  n0 <- sum(x$views <= 0); if (n0) say("  ", n0, " posts with 0 views dropped after imputation (", group[1], ")")
  x |> filter(views > 0) |> group_by(group, id, week) |>
    summarise(y = log(mean(views)), n = n(), .groups = "drop")
}
pp <- readRDS(sub("weekly_aggregation", "cleaned_posts", WEEKLY_FILE))
need <- c("week", "main_list", "surface.id", "post_owner.id", "statistics.views")
if (length(miss <- setdiff(need, names(pp)))) stop("cleaned_posts lacks ", paste(miss, collapse = ", "))
pp <- pp[!is.na(pp$post_owner.id) & pp$post_owner.id == pp$surface.id, c(need, intersect(c("statistics.reaction_count", "statistics.share_count", "statistics.comment_count", "restored"), names(pp)))]
GROUPS <- c(MAIN_GROUP, setdiff(sort(unique(as.character(pp$main_list))), MAIN_GROUP))
stopifnot("MAIN_GROUP not in the data" = MAIN_GROUP %in% pp$main_list)
pol <- bind_rows(lapply(GROUPS, function(g) { x <- pp[pp$main_list == g, ]
  to_weeks(x$surface.id, x$week, x$statistics.views, g) }))
STATS <- c("statistics.reaction_count", "statistics.share_count", "statistics.comment_count")
full <- function(x) if (all(STATS %in% names(x))) complete.cases(x[STATS]) & !(if ("restored" %in% names(x)) x$restored else FALSE) else rep(TRUE, nrow(x))
rule_differs <- !all(k <- full(pp))                                       # posts the paper's rule removes
pol_p <- if (rule_differs) to_weeks(pp$surface.id[k], pp$week[k], pp$statistics.views[k], "x") |> mutate(group = pol$group[match(id, pol$id)])
rm(pp, k); invisible(gc())

cdir <- dirname(COMP_FILE)
read_comp <- function(cp) {                                              # own posts of the comparison Pages, views imputed
  cp <- cp[!as.character(cp$surface.id) %in% DROP_IDS, ]
  cp$main_list <- "Comparison"                                           # imputed on all posts, as in the paper
  cp$v <- impute_views(cp$statistics.views, cp$main_list, calculate_imputation_params(cp, group_col = "main_list"))
  cp[!is.na(cp$post_owner.id) & cp$post_owner.id == cp$surface.id, ]
}
comp_weeks <- function(cp) to_weeks(cp$surface.id, wk_of(as.Date(cp$ct, tz = "UTC")), cp$v, "Comparison")
cp0 <- readRDS(file.path(cdir, "comparison_posts_IT.rds")); k <- full(cp0)
if (!all(k) && !rule_differs && any(STATS %in% names(cp0)))
  stop("comparison posts lack counts but no politicians' post does: the two files follow different rules")
rule_differs <- rule_differs || !all(k)
comp_p <- if (rule_differs) comp_weeks(read_comp(cp0[k, ]))
cp <- read_comp(cp0); rm(cp0, k)
if (!"text" %in% names(cp)) stop("comparison posts lack text: needed for the Italian-only check")
b <- as.Date(cp$ct, tz = "UTC") < POLICY
lang <- page_language(cp$surface.id[b], cp$text[b])                      # own posts before the policy, whatever WIN is
comp <- comp_weeks(cp)
rm(cp); invisible(gc())
stopifnot("an account is in both groups" = !any(comp$id %in% pol$id))

pf <- c(file.path(cdir, "pages.rds"), file.path(dirname(cdir), "pages.rds")); pf <- pf[file.exists(pf)][1]
meta <- tibble(id = unique(comp$id), family = NA_character_, ads = NA)
meta$language <- lang$language[match(meta$id, lang$id)]; meta$language[is.na(meta$language)] <- "unknown"
if (!is.na(pf)) {
  pg <- readRDS(pf)$pages; i <- match(meta$id, as.character(pg$id))
  if ("page_transparency.has_run_political_ads" %in% names(pg)) meta$ads <- as.logical(pg$page_transparency.has_run_political_ads)[i]
  if (exists("RANK_FAMILY") && "username" %in% names(pg))
    meta$family <- RANK_FAMILY[match(tolower(pg$username[i]), tolower(RANK_USERNAMES))]
}

# --- Model -----------------------------------------------------------------------
prep <- function(x) {                       # x needs id, week, y, pol (0/1)
  ev <- ev_name(x$week)
  for (e in names(EVENTS)) x[[paste0("ev_", e)]] <- x$pol * (ev %in% e)
  x$policy <- as.numeric(x$week >= POLICY & x$week < REVERSAL); x$post <- as.numeric(x$week >= REVERSAL)
  x$b_policy <- x$pol * x$policy; x$b_post <- x$pol * x$post
  x$q <- q_of(x$week)                       # a stub of under 7 weeks at the start joins the next quarter
  q1 <- min(x$q); if (n_distinct(x$week[x$q == q1]) < 7) x$q[x$q == q1] <- q1 + 1
  x |> group_by(id) |> mutate(w = 1 / n()) |> ungroup()
}
ev_terms <- function(x) { v <- paste0("ev_", names(EVENTS)); v[vapply(v, function(k) any(x[[k]] != 0), TRUE)] }
fit <- function(x, terms, weights = TRUE, events = TRUE) {
  f <- as.formula(paste("y ~", paste(c(terms, if (events) ev_terms(x)), collapse = " + "), "| id + week"))
  if (weights) feols(f, x, weights = ~w, vcov = ~id) else feols(f, x, vcov = ~id)
}
lin <- function(m, L) {                     # linear combination of named coefficients
  b <- coef(m)[names(L)]; V <- vcov(m)[names(L), names(L), drop = FALSE]
  est <- sum(L * b); se <- sqrt(drop(t(L) %*% V %*% L)); c(est = est, se = se, p = 2 * pnorm(-abs(est / se)))
}
H <- list(H1 = c(b_policy = 1), H2 = c(b_policy = -1, b_post = 1))
pct <- function(x) sprintf("%+.0f%%", 100 * (exp(x) - 1))
ci <- function(r, z = 1.96) sprintf("[%s, %s]", pct(r[["est"]] - z * r[["se"]]), pct(r[["est"]] + z * r[["se"]]))
row_of <- function(lbl, x, ...) {
  m <- fit(x, c("b_policy", "b_post"), ...); a <- lin(m, H$H1); b <- lin(m, H$H2)
  data.frame(spec = lbl, n_pol = n_distinct(x$id[x$pol == 1]), n_comp = n_distinct(x$id[x$pol == 0]),
             H1 = pct(a[["est"]]), H1_CI = ci(a), H1_p = signif(a[["p"]], 2),
             H2 = pct(b[["est"]]), H2_CI = ci(b), H2_p = signif(b[["p"]], 2),
             e1 = a[["est"]], e2 = b[["est"]])
}
show <- function(d) print(d[setdiff(names(d), c("e1", "e2"))], row.names = FALSE)
panel <- function(g, co = comp, po = pol) prep(bind_rows(filter(po, group == g) |> mutate(pol = 1), co |> mutate(pol = 0)))

X <- panel(MAIN_GROUP)
wks <- sort(unique(X$week))
say("Window ", format(min(wks)), " to ", format(max(wks)), ", ", length(wks), " weeks | ", MAIN_GROUP, ": ",
    n_distinct(X$id[X$pol == 1]), " accounts | comparison: ", n_distinct(X$id[X$pol == 0]), " Pages")
if (length(wks) != as.integer(diff(range(wks))) / 7 + 1) stop("weeks are missing from the panel")
cover <- X |> group_by(pol, id) |> summarise(base = any(!policy & !post), policy = any(policy == 1), post = any(post == 1), .groups = "drop")
say("Active in all three periods: ", sum(with(cover, base & policy & post & pol == 1)), " politicians, ",
    sum(with(cover, base & policy & post & pol == 0)), " Pages")

# --- 1. Main result, replications, robustness ---------------------------------------
say("\n1. Main contrast. H1 = policy period against baseline; H2 = after the reversal against the policy period.")
main <- row_of("MAIN", X); show(main)
m0 <- fit(X, c("b_policy", "b_post")); h1 <- lin(m0, H$H1); h2 <- lin(m0, H$H2)
net <- lin(m0, c(b_post = 1))
say("After the reversal against the baseline: ", pct(net[["est"]]), " ", ci(net), " (whether the loss was recovered)")
all3 <- cover$id[cover$base & cover$policy & cover$post]
say("\nRobustness")
IT_IDS <- meta$id[meta$language == "Italian"]
say("Main language of the Pages: ", paste(names(table(meta$language)), table(meta$language), collapse = ", "))
rob <- list(row_of("active in all three periods", prep(filter(X, id %in% all3))),
  row_of("account-weeks unweighted", X, weights = FALSE),
  row_of("no campaign terms", X, events = FALSE),
  row_of("campaign weeks removed", prep(filter(X, is.na(ev_name(week))))),
  row_of("to 4 Oct 2025 (before the EU ads stop)", prep(filter(X, week < EU_ADS))),
  if (any(!is.na(meta$ads))) row_of("without Pages with political ads", prep(filter(X, pol == 1 | id %in% meta$id[meta$ads %in% FALSE]))),
  if (sum(meta$language == "Italian") > 1) row_of("Italian-language Pages only", prep(filter(X, pol == 1 | id %in% IT_IDS))),
  if (rule_differs) row_of("posts with missing counts removed (paper's rule)", panel(MAIN_GROUP, comp_p, pol_p)),
  row_of("baseline from January 2021 (paper's)", prep(filter(X, week >= as.Date("2021-01-03")))))
rob <- do.call(rbind, rob); show(rob)

# --- 2. Event study by quarter ---------------------------------------------------------
qn <- function(q) ifelse(q < 0, paste0("qm", -q), paste0("qp", q))
event_study <- function(x, omit = -1) {
  qs <- setdiff(sort(unique(x$q)), omit)
  for (q in qs) x[[qn(q)]] <- x$pol * (x$q == q)
  m <- fit(x, qn(qs)); list(m = m, qs = qs, omit = omit)
}
contrast_to <- function(es, ref) {            # every quarter minus the mean of the reference quarters
  all_q <- sort(c(es$qs, es$omit)); keep <- qn(es$qs)
  t(sapply(all_q, function(q) { L <- setNames(numeric(length(keep)), keep)
    if (q != es$omit) L[qn(q)] <- 1
    r <- setdiff(ref, es$omit); L[qn(r)] <- L[qn(r)] - 1 / length(ref)
    if (all(L == 0)) c(q = q, est = 0, se = 0, p = NA) else c(q = q, lin(es$m, L)) }))
}
es <- event_study(X)
base_q <- sort(unique(X$q[X$q < 0]))
ref_q <- if (min(wks) < as.Date("2020-12-27")) base_q[q_start(base_q) < as.Date("2021-01-01")] else min(base_q)
es_tab <- as.data.frame(contrast_to(es, ref_q))
pre <- qn(setdiff(base_q, -1))
pre_wald <- function(es, k) { b <- coef(es$m)[k]; V <- vcov(es$m)[k, k, drop = FALSE]
  pchisq(drop(t(b) %*% solve(V, b)), length(k), lower.tail = FALSE) }
pre_p <- pre_wald(es, pre)
say("\n2. Event study, 13-week quarters; reference: ", if (length(ref_q) > 1) "mean of the 2020 quarters" else "first baseline quarter")
print(data.frame(quarter_from = q_start(es_tab$q), change = pct(es_tab$est),
                 CI = mapply(function(e, s) ci(c(est = e, se = s)), es_tab$est, es_tab$se)), row.names = FALSE)
say("Pre-trend, joint test that all ", length(base_q), " baseline quarters are equal: p = ", signif(pre_p, 3))

# --- 3. Placebo dates inside the baseline -------------------------------------------------
placebo <- function(x) {
  b <- filter(x, week < POLICY)
  d <- q_start(setdiff(base_q, min(base_q)))      # the crisis term covers 10 Jan to 13 Feb 2021, so a step on
  d <- sort(c(d[d != as.Date("2021-01-10")], FEB21))   # 10 Jan is the same test as Meta's date
  r <- t(sapply(as.character(d), function(k) { z <- b; z$b_plc <- z$pol * (z$week >= as.Date(k)); z <- prep(z)
    lin(fit(z, "b_plc"), c(b_plc = 1)) }))
  data.frame(date = d, change = pct(r[, "est"]), CI = apply(r, 1, ci), p = signif(r[, "p"], 2),
             p_holm = signif(p.adjust(r[, "p"], "holm"), 2), est = r[, "est"], se = r[, "se"])
}
plc <- placebo(X)
say("\n3. Placebo dates, baseline weeks only (2021-02-14 = Meta's first tests, Italy not named)")
print(plc[1:5], row.names = FALSE)

# --- 4. Non-political families as pseudo-treated ---------------------------------------------
fam <- NULL
fams <- names(which(table(meta$family) >= 5))
if (length(fams) > 1) {
  say("\n4. Each non-political family against the other families")
  fam <- do.call(rbind, lapply(fams, function(f) row_of(f, prep(comp |> inner_join(meta, by = "id") |>
           filter(!is.na(family)) |> mutate(pol = as.numeric(family == f)) |> select(-ads, -language)))))
  names(fam)[2:3] <- c("n_family", "n_others")
  fam$H1_holm <- signif(p.adjust(fam$H1_p, "holm"), 2); fam$H2_holm <- signif(p.adjust(fam$H2_p, "holm"), 2)
  show(fam)
  say("Families with an H1 estimate at least as low as the politicians': ", sum(fam$e1 <= main$e1),
      "; with an H2 estimate at least as high: ", sum(fam$e2 >= main$e2), " of ", nrow(fam))
} else say("\n4. Family test skipped: needs pages.rds, RANK_USERNAMES and RANK_FAMILY")

# --- 5. Permutation of the politician label (studentised) ---------------------------------------
set.seed(20261222)
ids <- unique(X$id); lab <- X$pol[match(ids, X$id)]; at <- match(X$id, ids)
t_of <- function(x) { m <- fit(x, c("b_policy", "b_post")); vapply(H, function(L) { r <- lin(m, L); r[["est"]] / r[["se"]] }, 0) }
t_obs <- t_of(X); Xp <- X; ev <- ev_name(X$week); tic <- Sys.time()
t_perm <- vapply(seq_len(N_PERM), function(b) {
  pl <- sample(lab)[at]; Xp$b_policy <- pl * X$policy; Xp$b_post <- pl * X$post
  for (e in names(EVENTS)) Xp[[paste0("ev_", e)]] <- pl * (ev %in% e)
  t_of(Xp) }, numeric(2))
perm_p <- (1 + rowSums(abs(t_perm) >= abs(t_obs))) / (N_PERM + 1)
say("\n5. Permutation of the label, ", N_PERM, " draws (", round(as.numeric(difftime(Sys.time(), tic, units = "secs"))),
    " s): H1 p = ", signif(perm_p[["H1"]], 2), ", H2 p = ", signif(perm_p[["H2"]], 2))

# --- 6. Rambachan-Roth bounds, relative magnitudes -------------------------------------------------
# Assumption: between consecutive quarters after the change, the politicians' trend departs from the
# comparison trend by at most M times the largest quarter-to-quarter departure seen before it.
# The bias of the average post coefficient is then at most M * (mean cumulated steps) * |largest pre step|.
# Interval = union over the candidate largest steps and signs, each a normal interval, so it is valid
# but conservative (wider than HonestDiD's hybrid). Breakdown = largest M whose interval excludes zero.
rr_terms <- function(es, pre_q, post_q) {
  nm <- qn(es$qs); L0 <- setNames(numeric(length(nm)), nm); L0[qn(post_q)] <- 1 / length(post_q)
  pq <- sort(c(pre_q, es$omit))
  D <- lapply(seq_along(pq)[-1], function(i) { L <- L0 * 0
    if (pq[i] != es$omit) L[qn(pq[i])] <- 1
    if (pq[i - 1] != es$omit) L[qn(pq[i - 1])] <- L[qn(pq[i - 1])] - 1
    L })
  list(L0 = L0, D = D, cum = mean(seq_along(post_q)))
}
rr_ci <- function(es, tm, M) {
  r <- vapply(c(tm$D, lapply(tm$D, `-`)), function(L) { x <- lin(es$m, tm$L0 + M * tm$cum * L)
    c(x[["est"]] - 1.96 * x[["se"]], x[["est"]] + 1.96 * x[["se"]]) }, numeric(2))
  c(min(r[1, ]), max(r[2, ]))
}
breakdown <- function(es, pre_q, post_q) {
  tm <- rr_terms(es, pre_q, post_q); out0 <- function(M) { i <- rr_ci(es, tm, M); i[1] > 0 || i[2] < 0 }
  if (!out0(0)) return(0)
  lo <- 0; hi <- 8; if (out0(hi)) return(hi)
  for (k in 1:30) { mid <- (lo + hi) / 2; if (out0(mid)) lo <- mid else hi <- mid }
  lo
}
pol_q <- sort(unique(X$q[X$policy == 1])); post_q <- sort(unique(X$q[X$post == 1]))
es2 <- event_study(X, omit = max(pol_q))
first <- function(q, k) head(q, k)
bd <- data.frame(test = c("H1", "H1", "H2", "H2"), post_period = c("first quarter", "whole period", "first quarter", "whole period"),
  breakdown_M = c(breakdown(es, setdiff(base_q, -1), first(pol_q, 1)), breakdown(es, setdiff(base_q, -1), pol_q),
                  breakdown(es2, setdiff(pol_q, max(pol_q)), first(post_q, 1)), breakdown(es2, setdiff(pol_q, max(pol_q)), post_q)))
bd$breakdown_M <- round(bd$breakdown_M, 2)
say("\n6. Rambachan-Roth breakdown values (0 = not significant even with parallel trends; above 1 = survives a\n",
    "   violation per quarter as large as the largest one seen before the change)")
print(bd, row.names = FALSE)

# --- 7. Replications ---------------------------------------------------------------------------------
say("\n7. The other political groups against the same Pages")
repl <- do.call(rbind, lapply(setdiff(GROUPS, MAIN_GROUP), function(g) { x <- panel(g); r <- row_of(g, x)
  r$pretrend_p <- signif(pre_wald(event_study(x), pre), 2)
  k <- placebo(x); r$min_placebo_holm <- min(k$p_holm); r }))
if (!is.null(repl)) show(repl)

# --- 8. Reading fixed in advance ------------------------------------------------------------------------
size_ratio <- max(abs(plc$est)) / min(abs(h1[["est"]]), abs(h2[["est"]]))   # the size rule: must be below .5
say("\nLargest placebo step as a share of the smaller of H1 and H2 (log scale): ", round(size_ratio, 2))
# Checks reported beside the verdict, which stays on the main comparison
rule_on <- function(lbl, z) {
  m <- fit(z, c("b_policy", "b_post")); a <- lin(m, H$H1); b <- lin(m, H$H2)
  r <- max(abs(placebo(z)$est)) / min(abs(a[["est"]]), abs(b[["est"]]))
  out <- c(size_ratio = r, holds = as.numeric(a[["est"]] < 0 && a[["p"]] < .05 && b[["est"]] > 0 && b[["p"]] < .05 && r < .5))
  say(lbl, ": placebo share ", round(r, 2), "; H1, H2 and size rule ", if (out[["holds"]] == 1) "all hold" else "do not all hold")
  out
}
it_check <- if (length(IT_IDS) > 1) rule_on(paste0("Italian-language Pages only (", length(IT_IDS), ")"), prep(filter(X, pol == 1 | id %in% IT_IDS)))
p_check <- if (rule_differs) rule_on("Posts with missing counts removed (paper's rule)", panel(MAIN_GROUP, comp_p, pol_p))
H1_ok <- h1[["est"]] < 0 && h1[["p"]] < .05; H2_ok <- h2[["est"]] > 0 && h2[["p"]] < .05
checks <- c(size_rule = size_ratio < .5, permutation = all(perm_p < .05))
old_rule <- pre_p >= .05 && all(plc$p_holm >= .05)               # replaced 22 Dec 2026, still reported
verdict <- if (H1_ok && H2_ok && all(checks)) "A HOLDS" else "ATTRIBUTION NOT ESTABLISHED"
say("\n8. Rules of plan_it_v3.md: H1 ", if (H1_ok) "holds" else "does not hold", ", H2 ", if (H2_ok) "holds" else "does not hold",
    " | checks: ", paste(names(checks), ifelse(checks, "pass", "FAIL"), collapse = ", "), "\n   => ", verdict,
    "\n   (Replaced rule, no significant pre-trend or placebo date: ", if (old_rule) "pass" else "FAIL", ")")

# --- Figure ---------------------------------------------------------------------------------------------
es_tab$mid <- q_start(es_tab$q) + 45
g <- ggplot(es_tab, aes(mid, 100 * (exp(est) - 1))) +
  annotate("rect", xmin = POLICY, xmax = REVERSAL, ymin = -Inf, ymax = Inf, fill = "grey90") +
  geom_hline(yintercept = 0, colour = "grey50") + geom_vline(xintercept = FEB21, linetype = "dotted") +
  geom_linerange(aes(ymin = 100 * (exp(est - 1.96 * se) - 1), ymax = 100 * (exp(est + 1.96 * se) - 1)), colour = "#2a6f97") +
  geom_point(colour = "#2a6f97", size = 2) + theme_minimal(base_size = 11) +
  labs(x = NULL, y = "Politicians' reach relative to non-political Pages, %",
       title = "Relative reach of re-elected MPs by quarter",
       caption = "Change from the reference (2020 where available), 95% CI, errors clustered by account.\nGrey: policy period. Dotted: Meta's first tests, February 2021 (Italy not named).")
ggsave(file.path(FIG_DIR, "figC1_event_study_IT.png"), g, width = 8, height = 4.6, dpi = 200, bg = "white")
did <- list(main = main, italian = it_check, paper_rule = p_check, languages = table(meta$language), h1 = h1, h2 = h2, robustness = rob, event_study = es_tab, pretrend_p = pre_p, placebo = plc,
            families = fam, permutation_p = perm_p, breakdown = bd, replications = repl, checks = checks, size_ratio = size_ratio, old_rule = old_rule, verdict = verdict)
if (exists("OUT_FILE")) saveRDS(did, OUT_FILE)                         # aggregates only
