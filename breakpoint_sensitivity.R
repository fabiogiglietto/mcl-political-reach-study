# =============================================================================
# Breakpoint validity and reliability (plan_it_v3.md; Italy, also usable for BR)
#
# Runs in the SRE, R kernel. Makes NO MCL calls and spends no budget. Shows
# aggregates only (dates, counts, weekly group means), as printed tables and as
# figures, since the notebook export keeps images and drops text.
#
#   Part A, the Brazilian appendix for this country:
#     Table A1 / Figure A1  T1-T3 by minimum segment, PELT default and matched
#     Table A2              number of breaks without the cap, BIC and LWZ
#     Table A3              retained breakpoints without the cap
#     Table A4 / Figure A2  every retained breakpoint starts a phase
#   Part B, reliability:
#     B1  grid over tolerance, PELT penalty, cap, scale (Figure B1)
#     B2  split-halves of accounts (needs the cleaned_posts file)
#     B3  block bootstrap of the residuals around the fitted phases
#     B4  false positives: AR(1) series with no break
#     B5  recovery of known breaks in AR(1) noise
#
# The procedure is the published one (notebooks/05_breakpoint_analysis.ipynb):
# Bai-Perron mean shift, h = 0.15, at most 3 breaks, BIC; PELT cpt.meanvar, BIC;
# single-linkage clusters at 30 days; kept if both algorithms detect it.
# Part A2-A4 follow Bruna Paroni's script 05e.
#
# Settings from an earlier cell (defaults below): COUNTRY, WEEKLY_FILE,
# DISCOVERY, SEG_WEEKS (minimum segments in weeks; the first is the main one;
# for the long window set c(38, 25, 12, 6)), EXPECT (dates the main
# specification must return, or NULL), N_SPLIT, N_BOOT, N_SIM, FIG_DIR,
# RUN_B2 (FALSE skips the post-level file).
# =============================================================================

suppressMessages({library(dplyr); library(strucchange); library(changepoint); library(ggplot2)})
options(width = 200)
if (!exists("COUNTRY")) COUNTRY <- "IT"
if (!exists("WEEKLY_FILE")) WEEKLY_FILE <- c(
  IT = "/home/jovyan/shared/itapol/final_dataset/cleaned_data/weekly_aggregation_20251226_095115.rds",
  BR = NA)[[COUNTRY]]
if (!exists("N_SPLIT")) N_SPLIT <- 200L
if (!exists("N_BOOT")) N_BOOT <- 500L
if (!exists("N_SIM")) N_SIM <- 500L
if (!exists("FIG_DIR")) FIG_DIR <- NULL
if (!exists("RUN_B2")) RUN_B2 <- TRUE
stopifnot("COUNTRY must be IT or BR" = COUNTRY %in% c("IT", "BR"),
          "WEEKLY_FILE missing" = file.exists(WEEKLY_FILE))

METRICS <- c("avg_views", "avg_reactions", "avg_shares", "avg_comments")
TOLERANCE <- 30
REVERSAL_FROM <- as.Date("2024-09-01")
LABELS <- list(
  IT = c(MPs_Reelected = "Re-elected MPs", MPs_New = "New MPs",
         Prominent_Politicians = "Prominent politicians", Extremists = "Extremists"),
  BR = c(MPs_Active2021_Reelected2022 = "Re-elected MCs", MPs_Elected_2022 = "Newly elected MCs",
         Prominent_Politicians = "Prominent politicians"))[[COUNTRY]]
COLOURS <- c("#1f77b4", "#ff7f0e", "#d62728", "#9467bd")
if (!exists("DISCOVERY")) DISCOVERY <- names(LABELS)[1]
ELEC <- list(
  IT = data.frame(start = as.Date(c("2020-08-20", "2022-08-01", "2024-05-01", "2025-05-09", "2026-02-20")),
                  end   = as.Date(c("2020-09-30", "2022-11-30", "2024-07-31", "2025-06-15", "2026-03-31"))),
  BR = data.frame(start = as.Date(c("2022-08-01", "2024-09-20")), end = as.Date(c("2022-11-30", "2024-12-08"))))[[COUNTRY]]
META <- as.Date(c("2021-02-10", "2021-08-31", "2021-10-13", "2022-07-19", "2023-04-20", "2024-09-04", "2025-01-07"))
# The paper's dates: the main specification on the paper's own window must return them.
if (!exists("EXPECT")) EXPECT <- list(IT = c("2021-09-19", "2023-01-01", "2025-03-09"),
                                      BR = c("2021-09-26", "2023-04-30", "2025-03-09"))[[COUNTRY]]

# --- Detection -----------------------------------------------------------------
# Optimal partitions for a shift in the mean, by dynamic programming on
# cumulative sums. Same optimum and BIC choice as strucchange::breakpoints(y ~ 1),
# which is too slow for the thousands of refits in part B (equality is checked below).
bp_fit <- function(y, seg, max_breaks) {
  n <- length(y); seg <- as.integer(seg)
  y <- y - mean(y); c1 <- c(0, cumsum(y)); c2 <- c(0, cumsum(y^2))
  ssr <- function(i, j) c2[j + 1] - c2[i] - (c1[j + 1] - c1[i])^2 / (j - i + 1)     # y[i..j]
  M <- min(max_breaks, floor(n / seg) - 1L)
  cost <- rep(Inf, n); cost[seg:n] <- ssr(1L, seg:n)
  rss <- cost[n]; back <- matrix(NA_integer_, n, max(M, 1L))
  for (m in seq_len(M)) {
    new <- rep(Inf, n)
    for (j in ((m + 1L) * seg):n) {
      k <- (m * seg):(j - seg); v <- cost[k] + ssr(k + 1L, j); w <- which.min(v)
      new[j] <- v[w]; back[j, m] <- k[w]
    }
    cost <- new; rss <- c(rss, cost[n])
  }
  path <- function(m) { out <- integer(0); j <- n
    while (m > 0) { j <- back[j, m]; out <- c(j, out); m <- m - 1L }; out }
  k <- seq_along(rss) - 1
  crit <- function(pen) n * (log(rss) + 1 - log(n) + log(2 * pi)) + pen * 2 * (k + 1)
  list(bic = path(which.min(crit(log(n))) - 1L), lwz = path(which.min(crit(0.299 * log(n)^2.1)) - 1L),
       k_bic = which.min(crit(log(n))) - 1L, k_lwz = which.min(crit(0.299 * log(n)^2.1)) - 1L, max = M)
}
max_free <- function(n, seg) ceiling(n / seg) - 2L                  # strucchange's default maximum
pelt_fit <- function(y, minseg = 2L, pen_mult = 1) {
  if (sd(y) == 0) return(integer(0))
  p <- suppressWarnings(if (pen_mult == 1) cpt.meanvar(y, method = "PELT", penalty = "BIC", minseglen = minseg)
    else cpt.meanvar(y, method = "PELT", penalty = "Manual", pen.value = pen_mult * 3 * log(length(y)), minseglen = minseg))
  cp <- cpts(p); cp[cp < length(y)]
}
no_T <- function() setNames(as.Date(c(NA, NA, NA)), c("T1", "T2", "T3"))   # as.Date() drops names
# Y: matrix weeks x metrics; returns clusters and T1-T3
detect <- function(Y, week, seg, cap = 3L, pelt_seg = 2L, tol = TOLERANCE, pen_mult = 1) {
  n <- nrow(Y); if (is.na(cap)) cap <- max_free(n, seg)
  det <- do.call(rbind, lapply(colnames(Y), function(m) {
    b <- bp_fit(Y[, m], seg, cap)$bic; p <- pelt_fit(Y[, m], pelt_seg, pen_mult)
    data.frame(date = week[c(b, p)], metric = rep(m, length(b) + length(p)),
               algorithm = rep(c("BP", "PELT"), c(length(b), length(p))))
  }))
  if (!nrow(det)) return(list(clusters = NULL, retained = NULL, T = no_T(), n = c(NA, NA, NA)))
  det <- det[order(det$date), ]
  det$cl <- cumsum(c(1, as.numeric(diff(det$date)) > tol))
  cl <- do.call(rbind, lapply(split(det, det$cl), function(x) data.frame(
    date = median(x$date), lo = min(x$date), hi = max(x$date), hits = nrow(x),
    algorithms = length(unique(x$algorithm)))))
  ret <- cl[cl$algorithms == 2, ]
  c(list(clusters = cl, retained = ret), map_T(ret))
}
map_T <- function(ret) {                                            # notebook 05, step 5
  out <- no_T(); h <- c(NA, NA, NA); k <- nrow(ret)
  if (k >= 1) { out[1] <- ret$date[1]; h[1] <- ret$hits[1] }
  if (k == 2) { out[3] <- ret$date[2]; h[3] <- ret$hits[2] }
  if (k >= 3) {
    i3 <- which(ret$date >= REVERSAL_FROM)[1]; if (is.na(i3)) i3 <- k
    out[3] <- ret$date[i3]; h[3] <- ret$hits[i3]
    mid <- which(ret$date > out[1] & ret$date < out[3])
    if (length(mid)) { i2 <- mid[order(-ret$hits[mid], ret$date[mid])][1]; out[2] <- ret$date[i2]; h[2] <- ret$hits[i2] }
  }
  list(T = out, n = h)
}
in_elec <- function(d) vapply(as.Date(d), function(x) any(x >= ELEC$start & x <= ELEC$end), TRUE)
fd <- function(d) ifelse(is.na(d), "-", format(as.Date(d), "%d %b %Y"))
fdn <- function(d, n) ifelse(is.na(d), "-", paste0(fd(d), " (", n, ")", ifelse(!is.na(d) & in_elec(ifelse(is.na(d), 0, d)), "+", "")))
first_wk <- function(week, d) as.Date(vapply(as.Date(d), function(x) as.numeric(min(week[week >= x])), 0), origin = "1970-01-01")
show_fig <- function(p, name, w, h) {
  if (requireNamespace("repr", quietly = TRUE)) options(repr.plot.width = w, repr.plot.height = h)
  if (!is.null(FIG_DIR)) ggsave(file.path(FIG_DIR, paste0(name, "_", COUNTRY, ".png")), p, width = w, height = h, dpi = 200, bg = "white")
  if (is.null(FIG_DIR) || !interactive()) suppressWarnings(print(p))
}
say <- function(...) { cat(..., "\n", sep = ""); flush.console() }

# --- Data ----------------------------------------------------------------------
wk <- readRDS(WEEKLY_FILE)
GROUP_COL <- intersect(c("main_list", "sub_list"), names(wk))
GROUP_COL <- GROUP_COL[vapply(GROUP_COL, function(g) DISCOVERY %in% wk[[g]], TRUE)][1]
if (is.na(GROUP_COL)) stop("DISCOVERY group ", DISCOVERY, " not found in main_list or sub_list")
wk$grp <- as.character(wk[[GROUP_COL]]); wk$week <- as.Date(wk$week)
wk <- wk[order(wk$grp, wk$week), ]
disc <- wk[wk$grp == DISCOVERY, ]
week <- disc$week; n <- length(week); Y <- as.matrix(as.data.frame(disc)[, METRICS])
stopifnot("weeks must be unique, consecutive Sundays" = !anyDuplicated(week) && all(diff(week) == 7),
          "missing values in the discovery series" = all(is.finite(Y)))
if (!exists("SEG_WEEKS")) SEG_WEEKS <- floor(c(.15, .10, .05, .025) * n)
MAIN <- SEG_WEEKS[1]
seg_lab <- function(s) sprintf("%d weeks (h = %.3f)", as.integer(s), s / n)
say("Country ", COUNTRY, " | ", DISCOVERY, " | ", n, " weeks, ", fd(week[1]), " to ", fd(week[n]),
    " | main minimum segment ", seg_lab(MAIN))
say("Bai-Perron can place a break only from ", fd(week[MAIN]), " to ", fd(week[n - MAIN]))

ref <- lapply(METRICS, function(m) breakpoints(Y[, m] ~ 1, h = MAIN, breaks = 3)$breakpoints)
own <- lapply(METRICS, function(m) bp_fit(Y[, m], MAIN, 3L)$bic)
same <- mapply(function(a, b) identical(as.integer(a[!is.na(a)]), as.integer(b)), ref, own)
if (!all(same)) stop("bp_fit differs from strucchange for ", paste(METRICS[!same], collapse = ", "))
say("Check: bp_fit equals strucchange on all four metrics")

main <- detect(Y, week, MAIN)
say("Main specification: T1 ", fd(main$T[1]), ", T2 ", fd(main$T[2]), ", T3 ", fd(main$T[3]),
    " | clusters ", nrow(main$clusters), ", retained ", nrow(main$retained))
if (!is.null(EXPECT)) {
  if (!identical(as.character(unname(main$T)), as.character(EXPECT)))
    stop("Main specification does not reproduce the paper (", paste(EXPECT, collapse = ", "), "). Set EXPECT <- NULL only for a different window.")
  say("Reproduction gate passed: the paper's dates")
}

# --- Part A --------------------------------------------------------------------
specs <- rbind(data.frame(seg = SEG_WEEKS, pelt = 2L, type = "Bai-Perron"),
               data.frame(seg = SEG_WEEKS[SEG_WEEKS >= 10], pelt = SEG_WEEKS[SEG_WEEKS >= 10], type = "Matched"))
runs <- lapply(seq_len(nrow(specs)), function(i) detect(Y, week, specs$seg[i], pelt_seg = specs$pelt[i]))
specs$label <- paste0(ifelse(specs$type == "Matched", "Matched, ", "Bai-Perron, "), specs$seg, " weeks",
                      ifelse(seq_len(nrow(specs)) == 1, " (main)", ""))
A1 <- data.frame(Specification = specs$label, BP_min = specs$seg, PELT_min = specs$pelt,
  Earliest = fd(week[specs$seg]), Latest = fd(week[n - specs$seg]),
  T1 = vapply(runs, function(r) fdn(r$T[1], r$n[1]), ""),
  Shift_T1_weeks = vapply(runs, function(r) if (is.na(r$T[1])) NA_real_ else
    as.numeric(first_wk(week, r$T[1]) - first_wk(week, main$T[1])) / 7, 0),
  T2 = vapply(runs, function(r) fdn(r$T[2], r$n[2]), ""), T3 = vapply(runs, function(r) fdn(r$T[3], r$n[3]), ""),
  Retained = vapply(runs, function(r) max(0L, nrow(r$retained)), 0L))
say("\nTable A1. Breakpoints by minimum segment (detections in parentheses; + = inside an election window)")
print(A1, row.names = FALSE)

free <- lapply(SEG_WEEKS, function(s) lapply(METRICS, function(m) bp_fit(Y[, m], s, max_free(n, s))))
A2 <- data.frame(Minimum_segment = seg_lab(SEG_WEEKS), Max_breaks = vapply(SEG_WEEKS, function(s) max_free(n, s), 0))
for (j in seq_along(METRICS)) A2[[sub("avg_", "", METRICS[j])]] <-
  vapply(free, function(f) paste(f[[j]]$k_bic, "/", f[[j]]$k_lwz), "")
A2$Views_breaks_LWZ <- vapply(free, function(f) paste(fd(week[f[[1]]$lwz]), collapse = "; "), "")
say("\nTable A2. Breaks selected without the cap of three, BIC / LWZ"); print(A2, row.names = FALSE)

nocap <- lapply(SEG_WEEKS, function(s) detect(Y, week, s, cap = NA))
say("\nTable A3. Retained breakpoints without the cap (+ = inside an election window)")
for (i in seq_along(SEG_WEEKS)) { r <- nocap[[i]]
  say("  ", seg_lab(SEG_WEEKS[i]), ": ", nrow(r$retained), " retained: ",
      paste0(fd(r$retained$date), ifelse(in_elec(r$retained$date), "+", ""), collapse = "; "),
      " | T1 ", fd(r$T[1]), ", T2 ", fd(r$T[2]), ", T3 ", fd(r$T[3])) }

g1 <- do.call(rbind, lapply(seq_along(runs), function(i) data.frame(label = specs$label[i],
  marker = c("T1", "T2", "T3"), date = unname(runs[[i]]$T))))
g1 <- g1[!is.na(g1$date), ]; lev <- rev(specs$label); g1$label <- factor(g1$label, lev)
bands <- rbind(data.frame(label = specs$label, xmin = week[1], xmax = week[specs$seg]),
               data.frame(label = specs$label, xmin = week[n - specs$seg], xmax = week[n]))
bands$y <- match(bands$label, lev)
pA1 <- ggplot(g1, aes(date, label)) + scale_y_discrete(limits = lev) +
  geom_rect(data = bands, inherit.aes = FALSE, aes(xmin = xmin, xmax = xmax, ymin = y - .42, ymax = y + .42), fill = "grey85") +
  geom_vline(xintercept = main$T[1], linetype = "dashed", colour = "grey30") +
  geom_point(aes(colour = marker, shape = marker), size = 3.4) +
  scale_colour_manual(values = c(T1 = "#d62728", T2 = "#ff7f0e", T3 = "#2ca02c")) +
  scale_x_date(date_breaks = "6 months", date_labels = "%b %Y") +
  labs(x = NULL, y = NULL, colour = NULL, shape = NULL,
       caption = "Grey: weeks where Bai-Perron cannot place a break. Dashed line: T1 in the main specification.") +
  theme_minimal(base_size = 12) + theme(panel.grid.minor = element_blank(), legend.position = "top",
    axis.text.x = element_text(angle = 45, hjust = 1), plot.caption = element_text(hjust = 0))
show_fig(pA1, "figA1_min_segment", 11, 5)

# Table A4 / Figure A2: the ~5% segment (third value), no cap, every retained breakpoint a phase
iA4 <- min(3L, length(SEG_WEEKS)); ret <- nocap[[iA4]]$retained
starts <- c(week[1], first_wk(week, ret$date)); ends <- c(starts[-1] - 7, week[n])
groups <- intersect(names(LABELS), unique(wk$grp))
ph <- wk[wk$grp %in% groups & wk$week >= week[1] & wk$week <= week[n], ]
ph$phase <- findInterval(as.numeric(ph$week), as.numeric(starts))
A4 <- data.frame(Phase = paste0("P", seq_along(starts) - 1), Start = fd(starts), End = fd(ends),
  Weeks = as.integer(ends - starts) / 7 + 1, Breakpoint = c("-", fdn(ret$date, ret$hits)))
seg_m <- list()
for (g in groups) { x <- ph[ph$grp == g, ]; m <- vapply(seq_along(starts), function(p) mean(x$avg_views[x$phase == p], na.rm = TRUE), 0)
  A4[[LABELS[[g]]]] <- paste0(format(round(m), big.mark = ",", trim = TRUE), c("", sprintf(" (%+.1f%%)", 100 * (m[-1] / m[-length(m)] - 1))))
  seg_m[[g]] <- data.frame(group = LABELS[[g]], start = starts, end = ends + 7, m = m) }
say("\nTable A4. Mean weekly views per post, every retained breakpoint a phase: ", seg_lab(SEG_WEEKS[iA4]), ", no cap")
print(A4, row.names = FALSE)
seg_m <- do.call(rbind, seg_m); lv <- unname(LABELS[groups]); seg_m$group <- factor(seg_m$group, lv)
ph$group <- factor(LABELS[ph$grp], lv); el <- ELEC[ELEC$end >= week[1] & ELEC$start <= week[n], ]
lines <- data.frame(date = ret$date, type = ifelse(in_elec(ret$date), "dashed", "solid"))
pA2 <- ggplot(ph, aes(week, avg_views)) +
  geom_rect(data = el, inherit.aes = FALSE, aes(xmin = start, xmax = end, ymin = 0, ymax = Inf), fill = "grey90") +
  geom_vline(xintercept = META[META >= week[1] & META <= week[n]], colour = "#2ca02c", linetype = "dotted", linewidth = .7) +
  geom_vline(data = lines, aes(xintercept = date, linetype = type), colour = "grey35", linewidth = .45) + scale_linetype_identity() +
  geom_point(aes(colour = group), size = .8, alpha = .45) +
  geom_segment(data = seg_m, aes(x = start, xend = end, y = m, yend = m, colour = group), linewidth = 1.1) +
  scale_colour_manual(values = setNames(COLOURS[seq_along(lv)], lv), guide = "none") +
  scale_y_log10(labels = function(x) format(x, big.mark = ",", scientific = FALSE)) +
  scale_x_date(date_breaks = "6 months", date_labels = "%b %Y") + facet_wrap(~group, ncol = 1, scales = "free_y") +
  labs(x = NULL, y = "Views per post (log scale)", caption = paste0(
    "Horizontal lines: mean per phase. Grey lines: retained breakpoints (dashed inside an election window).\n",
    "Green dotted: Meta's announcements. Grey bands: election windows. Minimum segment ", seg_lab(SEG_WEEKS[iA4]), ", no cap.")) +
  theme_minimal(base_size = 11) + theme(panel.grid.minor = element_blank(), axis.text.x = element_text(angle = 45, hjust = 1),
    plot.caption = element_text(hjust = 0, colour = "grey30"), strip.text = element_text(face = "bold", hjust = 0))
show_fig(pA2, "figA2_all_breakpoints", 12, 2.8 * length(lv) + 1.5)

# --- Part B --------------------------------------------------------------------
near <- function(r, target, tol = 30) !is.null(r$retained) && nrow(r$retained) > 0 && any(abs(as.numeric(r$retained$date - target)) <= tol)
targets <- main$T[!is.na(main$T)]
rate <- function(rs) vapply(names(targets), function(t) mean(vapply(rs, near, TRUE, target = targets[[t]])), 0)
targets <- as.list(targets)

# B1 grid
grid <- expand.grid(seg = SEG_WEEKS, cap = c(3L, NA), tol = c(14, 30, 45), pen = c(1, 2), log = c(FALSE, TRUE))
gr <- lapply(seq_len(nrow(grid)), function(i) with(grid[i, ], detect(if (log) log(pmax(Y, 1e-9)) else Y, week, seg, cap, 2L, tol, pen)))
say("\nB1. Share of ", nrow(grid), " parameter settings with a retained breakpoint within 30 days of the main one")
print(round(rate(gr), 2))
for (v in names(grid)) { u <- unique(grid[[v]]); say("  by ", v, ": ", paste(vapply(u, function(x) {
  k <- if (is.na(x)) is.na(grid[[v]]) else grid[[v]] %in% x
  paste0(ifelse(is.na(x), "none", x), " = ", paste(sprintf("%.2f", rate(gr[k])), collapse = "/")) }, ""), collapse = " | ")) }
gd1 <- do.call(rbind, lapply(seq_along(gr), function(i) if (!is.null(gr[[i]]$retained) && nrow(gr[[i]]$retained))
  data.frame(i = i, date = gr[[i]]$retained$date, seg = grid$seg[i])))
gd1$rank <- match(gd1$i, order(grid$seg, grid$log, grid$pen, is.na(grid$cap), grid$tol))
pB1 <- ggplot(gd1, aes(date, rank, colour = factor(seg))) +
  geom_vline(xintercept = do.call(c, unname(targets)), linetype = "dashed", colour = "grey40") + geom_point(size = 1.1) +
  scale_colour_manual(values = COLOURS[seq_along(sort(unique(gd1$seg)))], name = "Minimum segment (weeks)") +
  scale_x_date(date_breaks = "6 months", date_labels = "%b %Y") +
  labs(x = NULL, y = "Parameter setting", caption = "Each row: retained breakpoints under one setting. Dashed lines: main specification.") +
  theme_minimal(base_size = 12) + theme(panel.grid.minor = element_blank(), legend.position = "top",
    axis.text.x = element_text(angle = 45, hjust = 1), plot.caption = element_text(hjust = 0))
show_fig(pB1, "figB1_grid", 11, 7)

# B2 split-halves: each half of the accounts gets its own weekly series
POSTS <- sub("weekly_aggregation", "cleaned_posts", WEEKLY_FILE)
if (RUN_B2 && file.exists(POSTS)) {
  set.seed(20261222)
  pp <- readRDS(POSTS); pp <- pp[as.character(pp[[GROUP_COL]]) == DISCOVERY & as.Date(pp$week) %in% week, ]
  id <- match(pp$surface.id, ids <- unique(pp$surface.id)); w <- match(as.Date(pp$week), week); K <- length(ids)
  src <- c("statistics.views", "statistics.reaction_count", "statistics.share_count", "statistics.comment_count")
  cell <- (id - 1L) * n + w
  S <- N <- list()
  for (j in 1:4) { v <- pp[[src[j]]]; ok <- !is.na(v); s <- k <- numeric(n * K)
    a <- rowsum(cbind(v[ok], 1), cell[ok]); s[as.integer(rownames(a))] <- a[, 1]; k[as.integer(rownames(a))] <- a[, 2]
    S[[j]] <- matrix(s, n); N[[j]] <- matrix(k, n) }
  rm(pp); invisible(gc())
  mk <- function(cols) { m <- vapply(1:4, function(j) rowSums(S[[j]][, cols, drop = FALSE]) / rowSums(N[[j]][, cols, drop = FALSE]), numeric(n)); colnames(m) <- METRICS; m }
  say("\nB2. Split-halves of ", K, " accounts. Rebuilt vs file series, max relative difference: ", signif(max(abs(mk(seq_len(K)) / Y - 1)), 2))
  both <- replicate(N_SPLIT, { a <- sample.int(K, K %/% 2); list(detect(mk(a), week, MAIN), detect(mk(-a), week, MAIN)) }, simplify = FALSE)
  h <- unlist(both, recursive = FALSE)
  print(data.frame(breakpoint = names(targets), date = fd(do.call(c, unname(targets))), found_in_a_half = round(rate(h), 2),
    found_in_both = round(vapply(targets, function(t) mean(vapply(both, function(b) near(b[[1]], t) && near(b[[2]], t), TRUE)), 0), 2)), row.names = FALSE)
} else say("\nB2 skipped (", if (RUN_B2) "no cleaned_posts file beside WEEKLY_FILE" else "RUN_B2 is FALSE", ")")

# Residuals around the main phases, on the log scale
LY <- log(pmax(Y, 1e-9)); cuts <- findInterval(as.numeric(week), as.numeric(c(week[1], do.call(c, unname(targets)))))
fitv <- apply(LY, 2, function(y) ave(y, cuts)); E <- LY - fitv
rho <- apply(E, 2, function(e) cor(e[-1], e[-n])); sdE <- apply(E, 2, sd)

# B3 moving-block bootstrap (8-week blocks, the four metrics resampled together)
set.seed(20261223); L <- 8L
bs <- replicate(N_BOOT, { i <- as.vector(outer(0:(L - 1), sample.int(n - L + 1, ceiling(n / L), TRUE), "+"))[1:n]
  detect(exp(fitv + E[i, ]), week, MAIN) }, simplify = FALSE)
say("\nB3. Block bootstrap, ", N_BOOT, " draws: share retained within 30 days, and 95% range of the nearest retained date within 26 weeks")
for (t in names(targets)) { x <- vapply(bs, function(r) { if (is.null(r$retained) || !nrow(r$retained)) return(NA_real_)
    d <- as.numeric(r$retained$date - targets[[t]]); d <- d[which.min(abs(d))]; if (abs(d) > 182) NA_real_ else d }, 0)
  q <- quantile(x, c(.025, .975), na.rm = TRUE); say("  ", t, " ", fd(targets[[t]]), ": ", sprintf("%.2f", rate(bs)[[t]]),
    " | ", fd(targets[[t]] + q[1]), " to ", fd(targets[[t]] + q[2])) }

# B4/B5 AR(1) noise with the observed autocorrelation and cross-metric correlation
R <- chol(cor(E) + diag(1e-8, 4))
noise <- function() { z <- matrix(rnorm((n + 50) * 4), ncol = 4) %*% R; out <- z
  for (t in 2:nrow(z)) out[t, ] <- rho * out[t - 1, ] + sqrt(1 - rho^2) * z[t, ]
  sweep(out[-(1:50), ], 2, sdE, "*") }
sim <- function(mu) { m <- exp(mu + noise()); colnames(m) <- METRICS; detect(m, week, MAIN) }
set.seed(20261224); flat <- matrix(colMeans(LY), n, 4, byrow = TRUE)
fp <- replicate(N_SIM, sim(flat), simplify = FALSE)
k <- vapply(fp, function(r) if (is.null(r$retained)) 0L else nrow(r$retained), 0L)
say("\nB4. No true break, AR(1) = ", paste(round(rho, 2), collapse = "/"), ": ", N_SIM, " series, share with any retained breakpoint ",
    sprintf("%.2f", mean(k > 0)), "; mean number ", sprintf("%.2f", mean(k)), "; share with three or more ", sprintf("%.2f", mean(k >= 3)))
rc <- replicate(N_SIM, sim(fitv), simplify = FALSE)
say("B5. True breaks at the main dates, observed step sizes: share recovered within 30 days ",
    paste(names(targets), sprintf("%.2f", rate(rc)), collapse = ", "))
shift <- c(-20, 20)                                          # breaks moved 20 weeks: does the date follow?
for (s in shift) { tt <- do.call(c, unname(targets)) + 7 * s; ok <- tt > week[MAIN] & tt < week[n - MAIN]
  if (!any(ok)) next
  cu <- findInterval(as.numeric(week), as.numeric(c(week[1], tt))); lev_m <- apply(LY, 2, function(y) tapply(y, cuts, mean))
  mu <- lev_m[cu, ]; r <- replicate(N_SIM, sim(mu), simplify = FALSE)
  say("    breaks moved ", s, " weeks: recovered ", paste(names(targets)[ok], sprintf("%.2f",
      vapply(tt[ok], function(x) mean(vapply(r, near, TRUE, target = x)), 0)), collapse = ", ")) }
say("Reading: a high B4 rate means a retained breakpoint alone is weak evidence of a real change; B2 and B3 say how stable its date is.")
