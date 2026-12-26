# =============================================================================
# Causal test B, step 3: did political posts lose more than the other posts of
# the same politician in the same month? (plan_it_v3.md)
#
# Runs in the SRE, R kernel. Makes NO MCL calls and spends no budget. Prints
# aggregates only.
#
#   log(views of post j) = account x month FE + b0 * political
#        + b1 * political x policy period + b2 * political x post-reversal + e
#   H1: b1 < 0       H2: b2 - b1 > 0       two-sided, .05, clustered by account
# The politician's popularity, audience and activity in a month cancel out. A
# demotion of whole accounts cancels out too: this test cannot see it.
# Classification errors pull both effects towards zero.
# October 2021 and January 2025 are split at the change (10 October, 5 January):
# otherwise a fall of all posts of an account in mid-month would be read as an
# effect on the political ones.
#
# Stops unless classify_political.py passed the go / no-go rule (result.json).
# Settings: POSTS_FILE, CONTENT_HOME (labels.csv), CONTENT_SHARED (result.json),
# MAIN_GROUP, FIG_DIR, OUT_FILE. Needs events_it.R in the same folder.
# =============================================================================
suppressMessages({library(dplyr); library(readr); library(fixest); library(ggplot2)}); options(width = 200); setFixest_notes(FALSE)
if (!exists("POSTS_FILE")) POSTS_FILE <- "/home/jovyan/itapol/v3/joined_to_2026-11-28/cleaned_posts_v3.rds"
if (!exists("CONTENT_HOME")) CONTENT_HOME <- "/home/jovyan/itapol/v3/content"
if (!exists("CONTENT_SHARED")) CONTENT_SHARED <- "/home/jovyan/shared/itapol/r39_comparison/v3/content"
if (!exists("MAIN_GROUP")) MAIN_GROUP <- "MPs_Reelected"
if (!exists("FIG_DIR")) FIG_DIR <- "."
say <- function(...) cat(..., "\n", sep = "")
source("events_it.R")
POLICY <- as.Date("2021-10-10"); REVERSAL <- as.Date("2025-01-05"); FEB21 <- as.Date("2021-02-14")

res_f <- file.path(CONTENT_SHARED, "result.json")
if (!file.exists(res_f)) stop("result.json is missing: the classifier has not been tested yet")
cl <- jsonlite::fromJSON(res_f)
say("Classifier ", cl$candidate, " | kappa ", round(cl$kappa, 2), " | test macro F1 ", round(cl$test_f1, 2), " | not political ", round(100 * cl$nonpolitical_share), "%")
if (!isTRUE(cl$go)) stop("NO GO: test B is reported as not feasible (plan_it_v3.md)")

lab <- read_csv(file.path(CONTENT_HOME, "labels.csv"), col_types = cols(id = "c", score = "d", political = "d"))
p <- readRDS(POSTS_FILE)
if (length(m <- setdiff(c("id", "date", "main_list", "surface.id", "post_owner.id", "statistics.views"), names(p)))) stop("POSTS_FILE lacks ", paste(m, collapse = ", "))
i <- match(lab$id, as.character(p$id))
if (anyNA(i)) stop(sum(is.na(i)), " classified posts are not in POSTS_FILE: the two files do not belong together")
x <- tibble(id = as.character(p$surface.id[i]), group = as.character(p$main_list[i]), date = as.Date(p$date[i]), views = p$statistics.views[i],
            video = if ("content_type" %in% names(p)) grepl("video|reel", tolower(p$content_type[i])) else FALSE,
            own = !is.na(p$post_owner.id[i]) & p$post_owner.id[i] == p$surface.id[i], pol = lab$political, score = lab$score)
rm(p, i, lab); invisible(gc())
stopifnot("posts of other accounts were classified" = all(x$own), "labels must be 0 or 1" = all(x$pol %in% 0:1))
say(sum(is.na(x$views) | x$views <= 0), " classified posts without views left out")
x <- x |> filter(!is.na(views), views > 0) |>
  mutate(y = log(views), month = format(date, "%Y-%m"), policy = as.numeric(date >= POLICY & date < REVERSAL), post = as.numeric(date >= REVERSAL),
         q = floor(as.numeric(date - POLICY) / 91), cell = paste(id, month, policy, post), event = in_event(wk_of(date)))
# posts in a cell with only one kind of post say nothing about the contrast
x <- x |> group_by(cell) |> mutate(mixed = min(pol) != max(pol)) |> ungroup() |> group_by(id) |> mutate(w = 1 / n()) |> ungroup()

lin <- function(m, L) { b <- coef(m)[names(L)]; V <- vcov(m)[names(L), names(L), drop = FALSE]
  est <- sum(L * b); se <- sqrt(drop(t(L) %*% V %*% L)); c(est = est, se = se, p = 2 * pnorm(-abs(est / se))) }
pct <- function(v) sprintf("%+.0f%%", 100 * (exp(v) - 1))
ci <- function(r) sprintf("[%s, %s]", pct(r[["est"]] - 1.96 * r[["se"]]), pct(r[["est"]] + 1.96 * r[["se"]]))
row_of <- function(lbl, d, more = NULL, weights = NULL, fe = "cell") {
  m <- feols(as.formula(paste("y ~ pol + pol:policy + pol:post", if (length(more)) paste("+", more), "|", fe)), d, vcov = ~id, weights = weights)
  k <- names(coef(m)); k1 <- grep("pol:policy|policy:pol", k, value = TRUE); k2 <- grep("pol:post$|post:pol$", k, value = TRUE)
  if (length(k1) != 1 || length(k2) != 1) return(NULL)                    # a period without both kinds of post
  a <- lin(m, setNames(1, k1)); b <- lin(m, setNames(c(-1, 1), c(k1, k2)))
  data.frame(spec = lbl, accounts = n_distinct(d$id[d$mixed]), posts = sum(d$mixed), H1 = pct(a[["est"]]), H1_CI = ci(a), H1_p = signif(a[["p"]], 2),
             H2 = pct(b[["est"]]), H2_CI = ci(b), H2_p = signif(b[["p"]], 2), e1 = a[["est"]], p1 = a[["p"]], e2 = b[["est"]], p2 = b[["p"]])
}
show <- function(d) print(d[setdiff(names(d), c("e1", "e2", "p1", "p2"))], row.names = FALSE)

say("\nPosts, share political, and share of posts in account-months with both kinds, by group and period:")
print(as.data.frame(x |> mutate(period = ifelse(policy == 1, "2 policy", ifelse(post == 1, "3 post", "1 baseline"))) |> group_by(group, period) |>
  summarise(posts = n(), political = round(mean(pol), 2), usable = round(mean(mixed), 2), .groups = "drop")), row.names = FALSE)

X <- filter(x, group == MAIN_GROUP); stopifnot("MAIN_GROUP has no classified posts" = nrow(X) > 0)
main <- row_of("MAIN", X); if (is.null(main)) stop("a period has no account-month with both kinds of post")
say("\n1. ", MAIN_GROUP, ". H1 = political posts against the others, policy period against baseline; H2 = after the reversal against the policy period."); show(main)
say("\n2. Robustness")
rob <- do.call(rbind, list(
  row_of("every account the same weight", X, weights = ~w),
  if (any(X$video) && !all(X$video)) row_of("video and other formats: own trend", X, more = "video + video:policy + video:post"),
  row_of("without campaign and event weeks", filter(X, is.na(event))),
  row_of("to 4 Oct 2025 (before the EU ads stop)", filter(X, date < wk_of(EU_ADS_END))),
  row_of("without uncertain posts (score within .10 of the threshold)", filter(X, abs(score - cl$threshold) > .10)),
  row_of("baseline from January 2021", filter(X, date >= WIN_PAPER[1])),
  row_of("account x week instead of month", mutate(X, wk = paste(id, wk_of(date))), fe = "wk")))
show(rob)

say("\n3. Political against other posts by 13-week quarter; reference: the last quarter before 10 October 2021")
q1 <- min(X$q); if (n_distinct(X$date[X$q == q1]) < 49) X$q[X$q == q1] <- q1 + 1
es <- feols(y ~ pol + i(q, pol, ref = -1) | cell, X, vcov = ~id)
k <- grep("^q::", names(coef(es)), value = TRUE); qs <- as.numeric(sub("q::(-?[0-9]+):pol", "\\1", k))
es_tab <- rbind(data.frame(q = qs, est = coef(es)[k], se = sqrt(diag(vcov(es)[k, k, drop = FALSE]))), data.frame(q = -1, est = 0, se = 0)) |> arrange(q)
es_tab$from <- POLICY + 91 * es_tab$q
print(data.frame(quarter_from = es_tab$from, change = pct(es_tab$est), CI = mapply(function(e, s) ci(c(est = e, se = s)), es_tab$est, es_tab$se)), row.names = FALSE)
pre <- k[qs < -1]; b <- coef(es)[pre]
pre_p <- if (length(pre)) pchisq(drop(t(b) %*% solve(vcov(es)[pre, pre, drop = FALSE], b)), length(pre), lower.tail = FALSE) else NA
B <- filter(X, date < POLICY) |> mutate(plc = as.numeric(date >= FEB21))
pm <- feols(y ~ pol + pol:plc | cell, B, vcov = ~id); plc <- lin(pm, setNames(1, grep("plc", names(coef(pm)), value = TRUE)))
ratio <- abs(plc[["est"]]) / min(abs(main$e1), abs(main$e2))
say("Pre-trend, joint test: p = ", signif(pre_p, 3), " | placebo step 14 February 2021 (Italy not named): ", pct(plc[["est"]]), " ", ci(plc), ", ",
    round(ratio, 2), " of the smaller of H1 and H2 (log scale)")

say("\n4. The other groups")
repl <- do.call(rbind, lapply(setdiff(sort(unique(x$group)), MAIN_GROUP), function(g) row_of(g, filter(x, group == g)))); if (!is.null(repl)) show(repl)

h1 <- main$e1 < 0 && main$p1 < .05; h2 <- main$e2 > 0 && main$p2 < .05
verdict <- if (h1 && h2 && ratio < .5) "B AGREES with test A's reading" else "B DOES NOT SHOW the content mechanism"
say("\n5. H1 ", if (h1) "holds" else "does not hold", ", H2 ", if (h2) "holds" else "does not hold", ", placebo ", if (ratio < .5) "below" else "NOT below", " half of the smaller effect => ", verdict)

g <- ggplot(es_tab, aes(from + 45, 100 * (exp(est) - 1))) + annotate("rect", xmin = POLICY, xmax = REVERSAL, ymin = -Inf, ymax = Inf, fill = "grey90") +
  geom_hline(yintercept = 0, colour = "grey50") + geom_vline(xintercept = FEB21, linetype = "dotted") +
  geom_linerange(aes(ymin = 100 * (exp(est - 1.96 * se) - 1), ymax = 100 * (exp(est + 1.96 * se) - 1)), colour = "#2a6f97") + geom_point(colour = "#2a6f97", size = 2) +
  theme_minimal(base_size = 11) + labs(x = NULL, y = "Political posts' views relative to\nother posts of the same politician, %", title = "Political and non-political posts of re-elected MPs, by quarter",
    caption = "Change from the quarter before 10 October 2021, 95% CI, errors clustered by account.\nGrey: policy period. Dotted: Meta's first tests, February 2021 (Italy not named).")
ggsave(file.path(FIG_DIR, "figC2_content_IT.png"), g, width = 8, height = 4.6, dpi = 200, bg = "white")
content <- list(classifier = cl, main = main, robustness = rob, event_study = es_tab, pretrend_p = pre_p, placebo = plc, placebo_ratio = ratio, replications = repl, verdict = verdict)
if (exists("OUT_FILE")) saveRDS(content, OUT_FILE)                       # aggregates only
