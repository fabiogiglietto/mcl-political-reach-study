# Offline test of collect_it_v3.R (and the UNITS path of collect_v2.R) on mock_mcl.R.
# Run from the repository root:  Rscript mock/run_mock_collect_it_v3.R
.libPaths(c("~/R/lib", .libPaths()))
Sys.sleep <- function(time) invisible(NULL)
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
source("mock/mock_mcl.R")
d <- tempfile("v3"); dir.create(d); V3_ROOT <- file.path(d, "v3")
BAD <- c("90071992547409912", "123456789012345")               # not in MCL: must be isolated
get0 <- client$get
client$get <- function(path, params = NULL) {
  if (any(unlist(params$surface_ids) %in% BAD)) stop('{"title":"Invalid Meta Content Library ID","error_subcode":3790088}')
  get0(path, params)
}
POL_FILE <- file.path(d, "pol.rds"); COMP_POSTS <- file.path(d, "comp.rds")
g <- rep(c("MPs_Reelected", "MPs_New", "Prominent_Politicians", "Extremists"), 5)
saveRDS(data.frame(surface.id = c(rep(mock$pages$id[1:20], 2), BAD), main_list = c(rep(g, 2), g[1:2])), POL_FILE)
saveRDS(data.frame(surface.id = rep(mock$pages$id[61:66], 3)), COMP_POSTS)
posts_n <- function() sum(mock$log == "POST facebook/posts/job")

source("collect_it_v3.R")
check(posts_n() == 0 && !any(grepl("^(POST|DELETE)", mock$log)), "default run makes estimates only: no POST, no DELETE")
check(identical(result$set, names(SETS)) && all(result$rows > 0), "all six sets are estimated")
check(all(drift == sort(drift)) && all(format(drift, "%w") == "0") && max(drift) + 6 < as.Date("2025-09-01"), "drift weeks are Sunday weeks before September 2025")
check(setequal(invalid, BAD) && !any(BAD %in% roster$pol$id) && nrow(roster$pol) == 20, "invalid IDs are isolated, valid ones kept")
first <- result
n_est <- sum(grepl("estimate", mock$log))
ESTIMATE_ONLY <- FALSE; RUN_SETS <- c("comp_2020", "drift")
source("collect_it_v3.R")
check(posts_n() == sum(first$jobs[first$set %in% RUN_SETS]), "only the approved sets are submitted, one job per chunk")
check(sum(grepl("estimate", mock$log)) == n_est, "cached estimates are reused")
check(all(vapply(mock$jobs, \(j) j$params$mode == "LIVE", TRUE)), "jobs are LIVE")
a <- posts_n(); source("collect_it_v3.R"); check(posts_n() == a, "rerun submits nothing new")
p <- readRDS(file.path(V3_ROOT, "drift", "comparison_posts_IT.rds")); w <- p$ct
check(all(vapply(as.Date(w), \(x) any(x >= drift & x <= drift + 6), TRUE)), "drift posts fall inside the four weeks")
check(!anyDuplicated(p$id) && all(p$surface.id %in% roster$pol$id), "no duplicates, politicians only")
cat("\nAll checks passed\n")
