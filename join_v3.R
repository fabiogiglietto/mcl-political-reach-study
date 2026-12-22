# =============================================================================
# Italy, version 3: one dataset for January 2020 - November 2026 (plan_it_v3.md)
#
# Runs in the SRE, R kernel, after collect_it_v3.R. Makes NO MCL calls and spends
# no budget. Writes post-level files in the SRE only; prints counts and weekly
# means by group, no names and no IDs.
#
# Every day comes from exactly one reading:
#   politicians   pol_2020      5 Jan 2020 -  2 Jan 2021
#                 paper's file  3 Jan 2021 - 31 Aug 2025   (read December 2025)
#                 pol_2025      1 Sep 2025 - 31 Dec 2025   (replaces the paper's)
#                 pol_2026      1 Jan 2026 - 28 Nov 2026
#   comparison    comp_2020     5 Jan 2020 -  2 Jan 2021
#                 14 Dec 2026   3 Jan 2021 - 29 Nov 2025
#                 comp_forward 30 Nov 2025 - 28 Nov 2026
#
# Rule for missing counts (22 December 2026). Meta often returns posts with 10,000
# or more reactions without a reaction count (ticket PPX-2158), so removing them,
# as the paper did, removes the most viewed posts. Here every post is kept in both
# groups; a missing reaction, share or comment count is left out of that mean only.
# The posts the paper removed for this reason are restored from its file from
# before the cleaning, with the nine accounts it lost completely (roster column
# "added"; their new readings are add_2020 and add_2025). published_rule/ has the same files without all these posts.
#
# Otherwise the paper's cleaning (notebooks/02_data_cleaning): views withheld below
# 100 are imputed by group with the notebook's power-law ratio. Posts from the
# paper's file keep their published values, imputed ones included, so before the
# restored posts are added, weeks that come only from that file must reproduce the
# published weekly means (checked). Comparison posts keep missing views: the
# analysis scripts impute them.
#
# Output in OUT_DIR, names and columns as the analysis scripts expect:
#   cleaned_posts_v3.rds, weekly_aggregation_v3.rds       (WEEKLY_FILE)
#   comparison_posts_IT.rds, comparison_weekly_IT.rds     (COMP_FILE), pages.rds
#   published_rule/ with the same files under the paper's rule (for the comparison)
# Nothing already in OUT_DIR is overwritten unless OVERWRITE is TRUE.
#
# Settings from an earlier cell: V3_ROOT, PAPER_WEEKLY, PAPER_RAW, COMP_DIR,
# OUT_DIR, WIN_END (a Saturday; "2025-11-29" joins 2020-2025 before the 2026 posts are
# collected), OVERWRITE. scripts/utils.R's two imputation functions must be
# defined (used for comparison_weekly_IT.rds only).
# =============================================================================
suppressMessages(library(dplyr))
options(width = 200)
if (!exists("V3_ROOT")) V3_ROOT <- "/home/jovyan/itapol/v3"
if (!exists("PAPER_WEEKLY")) PAPER_WEEKLY <- "/home/jovyan/shared/itapol/final_dataset/cleaned_data/weekly_aggregation_20251226_095115.rds"
if (!exists("PAPER_RAW")) PAPER_RAW <- "/home/jovyan/shared/itapol/final_dataset/combined_datasets/italian_political_accounts_20251226_074154.rds"
if (!exists("COMP_DIR")) COMP_DIR <- "/home/jovyan/shared/itapol/r39_comparison/IT"
if (!exists("WIN_END")) WIN_END <- "2026-11-28"
if (!exists("OUT_DIR")) OUT_DIR <- file.path(V3_ROOT, paste0("joined_to_", WIN_END))     # home: the shared folder is nearly full
if (!exists("OVERWRITE")) OVERWRITE <- FALSE
WIN <- as.Date(c("2020-01-05", WIN_END))
say <- function(...) cat(..., "\n", sep = "")
OUT <- c(posts = "cleaned_posts_v3.rds", weekly = "weekly_aggregation_v3.rds", cposts = "comparison_posts_IT.rds",
         cweekly = "comparison_weekly_IT.rds", pages = "pages.rds")
OUT <- c(OUT, setNames(file.path("published_rule", OUT[1:4]), paste0("p_", names(OUT)[1:4])))      # pages.rds is found one folder up
OUT <- setNames(file.path(OUT_DIR, OUT), names(OUT))
PAPER_POSTS <- sub("weekly_aggregation", "cleaned_posts", PAPER_WEEKLY)
stopifnot("WIN_END must be a Saturday after 31 August 2025" = format(WIN[2], "%w") == "6" && WIN[2] > as.Date("2025-09-06"),
          "output files exist already: set OVERWRITE <- TRUE or another OUT_DIR" = OVERWRITE || !any(file.exists(OUT)),
          "OUT_DIR is one of the input folders" = !normalizePath(OUT_DIR, mustWork = FALSE) %in% normalizePath(c(COMP_DIR, dirname(PAPER_WEEKLY), dirname(PAPER_RAW))),
          "imputation functions missing: define them from scripts/utils.R first" =
            exists("impute_views") && exists("calculate_imputation_params"))

# --- Which reading covers which days ----------------------------------------------
v3 <- function(set) file.path(V3_ROOT, set, "comparison_posts_IT.rds")
plan <- function(from, src, file) {
  from <- as.Date(from); to <- c(from[-1] - 1, as.Date("2026-11-28"))
  x <- data.frame(src, file, from, to); x <- x[x$from <= WIN[2], ]; x$to <- pmin(x$to, WIN[2]); x
}
POL <- plan(c("2020-01-05", "2021-01-03", "2025-09-01", "2026-01-01"), c("pol_2020", "paper", "pol_2025", "pol_2026"),
            c(v3("pol_2020"), PAPER_POSTS, v3("pol_2025"), v3("pol_2026")))
CMP <- plan(c("2020-01-05", "2021-01-03", "2025-11-30"), c("comp_2020", "comp_2021_25", "comp_forward"),
            c(v3("comp_2020"), file.path(COMP_DIR, "comparison_posts_IT.rds"), v3("comp_forward")))
roster <- readRDS(file.path(V3_ROOT, "roster.rds"))
ADDED <- if ("added" %in% names(roster$pol)) as.character(roster$pol$id[roster$pol$added]) else character(0)
EXTRA <- if (length(ADDED)) c(pol_2020 = v3("add_2020"), pol_2025 = v3("add_2025"))      # their part of two readings
if (length(miss <- setdiff(c(POL$file, CMP$file, PAPER_WEEKLY, PAPER_RAW, EXTRA), Filter(file.exists, c(POL$file, CMP$file, PAPER_WEEKLY, PAPER_RAW, EXTRA)))))
  stop("not collected yet, or moved: ", paste(miss, collapse = ", "),
       ". To join only 2020-2025, set WIN_END <- \"2025-11-29\"")

# --- Helpers ------------------------------------------------------------------------
STATS <- c("statistics.views", "statistics.reaction_count", "statistics.share_count", "statistics.comment_count")
KEEP <- c("id", "surface.id", "post_owner.id", "text", "content_type", "surface.type", STATS)
NEED <- setdiff(KEEP, c("text", "content_type", "surface.type"))
wk_of <- function(d) d - as.integer(format(d, "%w"))                     # Sunday weeks, as floor_date(date, "week")
as_id <- function(x, what, owner = FALSE) {                              # MCL masks owners that are not public: "non_public_..."
  x <- as.character(x)
  if (any(!grepl(if (owner) "^([0-9]+$|non.public)" else "^[0-9]+$", x[!is.na(x)]))) stop(what, ": IDs are not plain digits (stored as numbers?)")
  x
}
read_part <- function(p, need = NEED, extra = character(0)) {            # one row of POL or CMP
  x <- readRDS(p$file)
  if (length(m <- setdiff(c(need, extra), names(x)))) stop(p$src, " lacks ", paste(m, collapse = ", "))
  x$date <- if (p$src == "paper") as.Date(x$date) else as.Date(x$ct, tz = "UTC")
  x <- as.data.frame(x)[, c(intersect(KEEP, names(x)), "date", extra)]
  for (k in c("id", "surface.id", "post_owner.id")) x[[k]] <- as_id(x[[k]], p$src, k == "post_owner.id")
  x$source <- p$src
  x
}
in_part <- function(x, p) x[!is.na(x$date) & x$date >= p$from & x$date <= p$to, ]
no_gap <- function(x, plan, what) {                                      # every day has posts, and no post twice
  days <- seq(WIN[1], WIN[2], by = 1); gone <- setdiff(format(days), format(unique(x$date)))
  if (length(gone)) stop(what, ": no posts on ", length(gone), " days, first ", gone[1])
  if (anyDuplicated(x$id)) stop(what, ": duplicate post IDs")
}
dedupe <- function(x, what) {                                            # same post in two readings: keep the later one
  d <- duplicated(x$id, fromLast = TRUE); say(what, ": ", sum(d), " posts were in two readings, later one kept"); x[!d, ]
}

# The notebook's imputation (derive_imputation_ratio, generate_imputed_values)
nb_ratio <- function(views) {
  near <- views[!is.na(views) & views > 100 & views <= 500]
  if (length(near) < 100) return(1)
  br <- seq(100, 500, by = 50); n <- as.numeric(table(cut(near, br, include.lowest = TRUE))); mid <- br[-length(br)] + 25
  if (sum(n > 0) < 3) return(1)
  a <- coef(lm(log(n[n > 0]) ~ log(mid[n > 0])))[[2]] + 1
  r <- if (abs(a) > 1e-10) (50^a - 1) / (100^a - 50^a) else log(50) / log(2)
  if (is.na(r) || r <= 0 || r > 10) 1 else r
}
nb_impute <- function(n, ratio) {
  low <- runif(n) < ratio / (ratio + 1); v <- integer(n)
  if (any(low)) v[low] <- sample(1:50, sum(low), replace = TRUE)
  if (any(!low)) v[!low] <- sample(51:100, sum(!low), replace = TRUE)
  v
}

# --- Politicians ---------------------------------------------------------------------
say("Window ", format(WIN[1]), " to ", format(WIN[2]), ", ", as.integer(diff(WIN) + 1) / 7, " weeks\n")
paper <- read_part(POL[POL$src == "paper", ], extra = c("week", "main_list", "views_imputed"))
stopifnot("the paper's weeks are not Sunday weeks of its dates" = all(as.Date(paper$week) == wk_of(paper$date)),
          "the paper's file has missing views" = !anyNA(paper$statistics.views))
paper$week <- NULL; paper$main_list <- as.character(paper$main_list)
new <- lapply(which(POL$src != "paper"), function(i) { p <- POL[i, ]; x <- read_part(p)
  if (!p$src %in% names(EXTRA)) return(x)
  p$file <- EXTRA[[p$src]]; y <- read_part(p)
  if (any(x$surface.id %in% ADDED) || !all(y$surface.id %in% ADDED)) stop(p$src, ": the added accounts are not where they should be")
  bind_rows(x, y) }); names(new) <- POL$src[POL$src != "paper"]

# Same posts read twice, September 2025 on: dates must agree, views should
o <- paper[paper$date >= POL$from[POL$src == "pol_2025"], ]; n25 <- new$pol_2025
o <- o[o$date <= max(n25$date), ]; i <- match(o$id, n25$id); ok <- !is.na(i)
if (mean(o$date[ok] != n25$date[i[ok]]) > .001) stop("the two readings date the same posts differently (time zone?)")
seen <- ok & !o$views_imputed & !is.na(n25$statistics.views[i])
r <- n25$statistics.views[i] / o$statistics.views
say("Overlap from ", format(min(o$date)), " to ", format(max(o$date)), ": the paper's posts, and those the new reading returns")
print(as.data.frame(o |> mutate(back = ok, r = ifelse(seen, r, NA), acc_back = surface.id %in% n25$surface.id) |> group_by(main_list) |>
  summarise(posts = n(), not_returned = sum(!back), pct = round(100 * mean(!back), 1), accounts_gone = n_distinct(surface.id[!acc_back]),
            median_view_change = sprintf("%+.1f%%", 100 * (median(r, na.rm = TRUE) - 1)), .groups = "drop")), row.names = FALSE)
rm(o, n25, i, ok, seen, r)

raw <- bind_rows(lapply(names(new), function(s) in_part(new[[s]], POL[POL$src == s, ])))
rm(new); invisible(gc())
raw$main_list <- roster$pol$main_list[match(raw$surface.id, as.character(roster$pol$id))]
if (anyNA(raw$main_list)) stop("new posts from accounts outside the roster")
raw$restored <- raw$surface.id %in% ADDED                                  # not in the paper's sample
paper_ids <- paper$id
paper <- in_part(paper, POL[POL$src == "paper", ]); paper$restored <- FALSE

# Posts the paper removed for missing counts, from its file before the cleaning
old <- readRDS(PAPER_RAW)
if (length(m <- setdiff(c(NEED, "date"), names(old)))) stop("PAPER_RAW lacks ", paste(m, collapse = ", "))
old <- as.data.frame(old)[, c(intersect(KEEP, names(old)), "date")]
stopifnot("PAPER_RAW is not the file the paper's posts come from" = all(paper_ids %in% as.character(old$id)))
old$id <- as_id(old$id, "PAPER_RAW"); old <- old[!old$id %in% paper_ids, ]
for (k in c("surface.id", "post_owner.id")) old[[k]] <- as_id(old[[k]], "PAPER_RAW", k == "post_owner.id")
old$date <- as.Date(old$date); old$source <- "paper"; old$restored <- TRUE
gap1 <- !complete.cases(old[STATS[-1]])                                   # a post can have several copies, some with the count
if (!all(old$id %in% old$id[gap1])) stop("PAPER_RAW has posts removed for another reason than missing counts")
old <- old[order(gap1), ]; old <- old[!duplicated(old$id), ]
say("\nPosts the paper removed for missing counts: ", nrow(old), " (", sum(complete.cases(old[STATS[-1]])), " with the counts in another copy)")
old <- in_part(old, POL[POL$src == "paper", ])
old$main_list <- roster$pol$main_list[match(old$surface.id, as.character(roster$pol$id))]
say("  accounts not in the roster, left out: ", sum(is.na(old$main_list)), " posts"); old <- old[!is.na(old$main_list), ]
say("  restored, up to ", format(POL$to[POL$src == "paper"]), ": ", nrow(old), ", of which ", sum(old$surface.id %in% ADDED), " from ", length(ADDED), " added accounts")
raw <- bind_rows(raw, old); rm(old, paper_ids); invisible(gc())
raw$views_imputed <- is.na(raw$statistics.views)
bad <- !complete.cases(raw[STATS[-1]])
say("New and restored posts: ", nrow(raw), " | kept although reactions, shares or comments are missing: ", sum(bad))
for (k in STATS) raw[[k]] <- pmax(raw[[k]], 0)
if ("content_type" %in% names(raw)) raw$content_type[is.na(raw$content_type)] <- "mcl_unsupported_attachment"
set.seed(42)
groups <- sort(unique(paper$main_list))
stopifnot("the groups of the paper's file and of the roster differ" = setequal(groups, roster$pol$main_list))
imp <- lapply(groups, function(g) {
  obs <- c(paper$statistics.views[paper$main_list == g & !paper$views_imputed], raw$statistics.views[raw$main_list == g & !raw$views_imputed])
  ratio <- nb_ratio(obs); k <- which(raw$main_list == g & raw$views_imputed)
  raw$statistics.views[k] <<- nb_impute(length(k), ratio)
  data.frame(group = g, imputed = length(k), pct = round(100 * length(k) / sum(raw$main_list == g), 1), ratio = round(ratio, 2))
})
say("Views below 100 imputed in the new and restored posts:"); print(do.call(rbind, imp), row.names = FALSE)

pol <- bind_rows(paper, raw); rm(paper, raw); invisible(gc())
pol <- dedupe(pol[order(match(pol$source, POL$src)), ], "\nPoliticians")
no_gap(pol, POL, "politicians")
stopifnot("an account is in two groups" = !anyDuplicated(distinct(pol, surface.id, main_list)$surface.id),
          "accounts outside the roster" = all(pol$surface.id %in% as.character(roster$pol$id)))
pol <- pol |> mutate(sub_list = main_list, week = wk_of(date),
  total_engagement = statistics.reaction_count + statistics.share_count + statistics.comment_count,
  engagement_rate = if_else(statistics.views > 0, total_engagement / statistics.views, 0))

agg <- function(x) x |> group_by(week, main_list) |>                      # columns of the published file, and posts without reactions
  summarise(n_posts = n(), n_accounts = n_distinct(surface.id), n_imputed = sum(views_imputed),
            pct_imputed = round(100 * n_imputed / n_posts, 2), n_no_reactions = sum(is.na(statistics.reaction_count)),
            total_views = sum(as.numeric(statistics.views)), avg_views = mean(statistics.views), median_views = median(statistics.views),
            avg_reactions = mean(statistics.reaction_count, na.rm = TRUE), avg_shares = mean(statistics.share_count, na.rm = TRUE),
            avg_comments = mean(statistics.comment_count, na.rm = TRUE), avg_engagement_rate = mean(engagement_rate, na.rm = TRUE), .groups = "drop") |>
  mutate(week_end = week + 6, is_complete_week = TRUE)
n_weeks <- as.integer(diff(WIN) + 1) / 7
pub_rule <- !pol$restored & complete.cases(pol[STATS[-1]])                # what the paper's cleaning would keep
weekly <- agg(pol); weekly_p <- agg(pol[pub_rule, ])
for (x in list(weekly, weekly_p)) {
  if (any((cnt <- table(x$main_list)) != n_weeks)) stop("weeks missing for a group: ", paste(names(cnt), cnt, collapse = ", "), " (expected ", n_weeks, ")")
  if (!all(is.finite(as.matrix(x[grep("^avg_", names(x))])))) stop("a weekly mean is missing")
}

# Reproduction gate: under the published rule, weeks that come only from the paper's file
pub <- readRDS(PAPER_WEEKLY) |> mutate(week = as.Date(week), main_list = as.character(main_list))
cols <- c("n_posts", "n_accounts", "avg_views", "avg_reactions", "avg_shares", "avg_comments")
g <- inner_join(pub[c("week", "main_list", cols)], weekly_p[c("week", "main_list", cols)], by = c("week", "main_list"), suffix = c("", ".v3"))
same <- g[g$week + 6 <= POL$to[POL$src == "paper"], ]
gap <- max(sapply(cols, function(k) max(abs(same[[paste0(k, ".v3")]] / same[[k]] - 1), na.rm = TRUE)))
if (!nrow(same) || gap > 1e-9) stop("published weekly means not reproduced (", nrow(same), " rows, largest relative difference ", signif(gap, 3), ")")
say("Reproduction gate passed: ", n_distinct(same$week), " weeks x ", n_distinct(same$main_list), " groups equal the published file")
say("\nEffect of the rule: weekly mean views, this file / published")
g <- inner_join(pub[c("week", "main_list", "avg_views")], weekly[c("week", "main_list", "avg_views")], by = c("week", "main_list"), suffix = c("", ".v3")) |>
  mutate(r = avg_views.v3 / avg_views, weeks = ifelse(week + 6 <= POL$to[POL$src == "paper"], "same reading", "read again"))
print(as.data.frame(g |> group_by(weeks, main_list) |> summarise(n = n(), median = round(median(r), 3), min = round(min(r), 3), max = round(max(r), 3), .groups = "drop")), row.names = FALSE)
if (any(g$r[g$weeks == "same reading"] < .5)) stop("restoring posts halves a weekly mean: check PAPER_RAW")

# --- Comparison Pages -------------------------------------------------------------------
cmp <- bind_rows(lapply(seq_len(nrow(CMP)), function(i) { x <- readRDS(CMP$file[i])
  if (length(m <- setdiff(c(NEED, "ct", "text"), names(x)))) stop(CMP$src[i], " lacks ", paste(m, collapse = ", "))
  x <- as.data.frame(x)[, intersect(c(KEEP, "ct"), names(x))]
  for (k in c("id", "surface.id", "post_owner.id")) x[[k]] <- as_id(x[[k]], CMP$src[i], k == "post_owner.id")
  x$date <- as.Date(x$ct, tz = "UTC"); x$source <- CMP$src[i]; in_part(x, CMP[i, ]) }))
cmp <- dedupe(cmp, "\nComparison")
no_gap(cmp, CMP, "comparison Pages")
stopifnot("comparison Pages outside the roster" = all(cmp$surface.id %in% as.character(roster$comp)),
          "an account is in both groups" = !any(cmp$surface.id %in% pol$surface.id))
cmp$week <- wk_of(cmp$date); cmp$main_list <- "Comparison"
na_eng <- !complete.cases(cmp[STATS[-1]]); own <- !is.na(cmp$post_owner.id) & cmp$post_owner.id == cmp$surface.id
say(nrow(cmp), " posts, ", n_distinct(cmp$surface.id), " Pages | kept although reactions, shares or comments are missing: ", sum(na_eng),
    sprintf(" (%.2f%% of own posts)", 100 * mean(na_eng[own])))
no_gap(cmp[!na_eng, ], CMP, "comparison Pages under the published rule")
# imputed exactly as its_meta_dates.R does on the saved file, so its rebuilt series must match
comp_weekly <- function(x) {
  v <- impute_views(x$statistics.views, x$main_list, calculate_imputation_params(x, group_col = "main_list"))
  r <- tibble(week = x$week, id = x$surface.id, v = v, own = !is.na(x$post_owner.id) & x$post_owner.id == x$surface.id) |> group_by(week) |>
    summarise(n_posts = n(), n_pages = n_distinct(id), avg_views = mean(v), n_views = sum(!is.na(v)), own_avg_views = mean(v[own]), .groups = "drop")
  if (nrow(r) != n_weeks) stop("comparison weeks: ", nrow(r), ", expected ", n_weeks)
  r
}
cweekly <- comp_weekly(cmp); cweekly_p <- comp_weekly(cmp[!na_eng, ])

# --- The joins: four full weeks before and after ------------------------------------------
say("\nLevels around each join (mean of 4 full weeks before and after; the week of the join is left out):")
both <- bind_rows(weekly |> transmute(week, group = main_list, posts = n_posts, accounts = n_accounts, views = avg_views),
                  cweekly |> transmute(week, group = "Comparison", posts = n_posts, accounts = n_pages, views = avg_views))
joins <- rbind(cbind(POL[-1, c("src", "from")], comp = FALSE), cbind(CMP[-1, c("src", "from")], comp = TRUE))
jt <- bind_rows(lapply(seq_len(nrow(joins)), function(j) { d <- joins$from[j]
  both |> filter((group == "Comparison") == joins$comp[j]) |>
    mutate(side = case_when(week + 6 < d & week + 6 >= d - 28 ~ "before", week >= d & week < d + 28 ~ "after")) |>
    filter(!is.na(side)) |> group_by(join = paste(d, joins$src[j]), group) |>
    summarise(across(c(posts, accounts, views), list(before = ~ round(mean(.x[side == "before"])), after = ~ round(mean(.x[side == "after"])))), .groups = "drop") }))
print(as.data.frame(jt), row.names = FALSE)

# --- Save -----------------------------------------------------------------------------------
dir.create(file.path(OUT_DIR, "published_rule"), recursive = TRUE, showWarnings = FALSE)
saveRDS(pol, OUT[["posts"]]); saveRDS(weekly, OUT[["weekly"]])
saveRDS(as_tibble(cmp), OUT[["cposts"]]); saveRDS(list(weekly = cweekly), OUT[["cweekly"]])
saveRDS(pol[pub_rule, ], OUT[["p_posts"]]); saveRDS(weekly_p, OUT[["p_weekly"]])
saveRDS(as_tibble(cmp[!na_eng, ]), OUT[["p_cposts"]]); saveRDS(list(weekly = cweekly_p), OUT[["p_cweekly"]])
pf <- c(file.path(COMP_DIR, "pages.rds"), file.path(dirname(COMP_DIR), "pages.rds")); pf <- pf[file.exists(pf)][1]
if (is.na(pf)) say("\nNOTE: pages.rds not found: no family or political-ads checks later") else
  invisible(file.copy(pf, OUT[["pages"]], overwrite = OVERWRITE))
say("\nAccounts per group: roster, and with posts in the joined file")
print(as.data.frame(full_join(count(roster$pol, main_list, name = "roster"),
  pol |> group_by(main_list) |> summarise(with_posts = n_distinct(surface.id), posts = n(), .groups = "drop"), by = "main_list")), row.names = FALSE)
say("Saved in ", OUT_DIR, ": ", nrow(pol), " politicians' posts, ", nrow(cmp), " comparison posts, ", n_weeks, " weeks")
say("WEEKLY_FILE <- \"", OUT[["weekly"]], "\"\nCOMP_FILE <- \"", OUT[["cweekly"]], "\"")
