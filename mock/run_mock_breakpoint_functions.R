# Offline test: scripts/breakpoint_functions.R must return what the code of
# notebook 05 returns, on simulated series with 0 to 5 planted breaks.
# Run from the repository root:  Rscript mock/run_mock_breakpoint_functions.R
.libPaths(c("~/R/lib", .libPaths()))
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
invisible(capture.output(source("scripts/breakpoint_functions.R")))
cells <- jsonlite::fromJSON("notebooks/05_breakpoint_analysis.ipynb", simplifyVector = FALSE)$cells
code <- paste(unlist(lapply(cells, function(x) if (x$cell_type == "code") c(unlist(x$source), "\n"))), collapse = "")
nb <- new.env()                                          # the notebook's own functions, untouched
for (e in parse(text = code)) if (is.call(e) && identical(e[[1]], as.name("<-")) &&
  as.character(e[[2]])[1] %in% c("detect_bai_perron", "detect_pelt", "build_consensus_breakpoints", "assign_final_breakpoints")) eval(e, nb)
check(length(ls(nb)) == 4, "the notebook's four functions were found")

weeks <- seq(as.Date("2021-01-03"), by = 7, length.out = 256); M <- c("avg_views", "avg_reactions", "avg_shares", "avg_comments")
one <- function(seed) { set.seed(seed)
  at <- sort(sample(20:236, seed %% 6)); lv <- cumsum(c(9, rnorm(length(at), 0, .5)))[findInterval(1:256, at) + 1]
  d <- data.frame(week = weeks, main_list = "MPs_Reelected")
  for (m in M) d[[m]] <- exp(lv + as.numeric(arima.sim(list(ar = .4), 256, sd = .15)))
  invisible(capture.output({
    cs <- nb$build_consensus_breakpoints(Filter(Negate(is.null), sapply(M, function(m) nb$detect_bai_perron(d, m), simplify = FALSE)),
                                         Filter(Negate(is.null), sapply(M, function(m) nb$detect_pelt(d, m), simplify = FALSE)))
    cv <- if (is.null(cs)) NULL else cs[cs$cross_validated, ]
    a <- if (NROW(cv)) nb$assign_final_breakpoints(cv) else list()
    cl <- cluster_breakpoints(run_multi_metric_detection(d, M))
    b <- if (NROW(cl) && any(cl$n_methods >= 2)) select_final_breakpoints(cross_validate_breakpoints(cl)) else list()
  }))
  same_cl <- if (is.null(cs)) !NROW(cl) else NROW(cl) == NROW(cs) && all(cl$consensus_date == cs$consensus_date, cl$n_detections == cs$n_methods, cl$strength == cs$strength)
  same_T <- setequal(names(a), names(b)) && all(vapply(names(a), function(k) a[[k]]$date == b[[k]]$date && a[[k]]$methods == b[[k]]$detections, TRUE))
  c(clusters = same_cl, T = same_T, k = NROW(cv))
}
r <- do.call(rbind, parallel::mclapply(1:120, one, mc.cores = 6))
cat("cross-validated breakpoints per series:"); print(table(r[, "k"]))
check(all(r[, "clusters"] == 1), "120 series: same clusters, counts and strength as the notebook")
check(all(r[, "T"] == 1), "120 series: same T1, T2, T3 as the notebook")
check(all(c(0, 1, 2, 3) %in% pmin(r[, "k"], 3)), "the cases with none, one, two and three or more breakpoints all occurred")

wk <- data.frame(week = weeks, main_list = rep(c("a", "b"), each = 256))
p <- findInterval(as.numeric(wk$week), as.numeric(weeks[c(60, 120, 200)])) + 1
set.seed(1); wk$avg_views <- ifelse(wk$main_list == "a", c(9, 6, 4, 8)[p], c(9, 6, 5, 3)[p]) + rnorm(512, 0, .2)
bk <- list(T1 = list(date = weeks[60]), T2 = list(date = weeks[120]), T3 = list(date = weeks[200]))
v <- validate_breakpoints_across_groups(wk, bk)
check(identical(v$validated, c(TRUE, FALSE)) && identical(v$pattern, c("DOWN DOWN UP", "DOWN DOWN DOWN")), "validation: down at T1 and up at T3")
v2 <- validate_breakpoints_across_groups(wk, bk[c("T1", "T3")])
check(identical(v2$pattern, c("DOWN UP", "DOWN DOWN")), "without T2 the middle is one phase")
cat("\nAll checks passed\n")
