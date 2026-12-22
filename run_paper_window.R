# Runs breakpoint_sensitivity.R or its_meta_dates.R on the files of join_v3.R,
# restricted to the paper's window (256 weeks from 3 January 2021).
# In the SRE; no MCL calls. Usage, from the folder with the scripts:
#   Rscript run_paper_window.R <bp|its> <new|published>
# "new" keeps posts whose reaction count is missing; "published" removes them,
# as the paper did (folder published_rule/). September-November 2025 comes from
# the December 2026 reading in both.
a <- commandArgs(trailingOnly = TRUE)
stopifnot(length(a) == 2, a[1] %in% c("bp", "its"), a[2] %in% c("new", "published"))
JOINED <- Sys.getenv("JOINED", "/home/jovyan/itapol/v3/joined_to_2025-11-29")
src <- if (a[2] == "new") JOINED else file.path(JOINED, "published_rule")
out <- file.path(JOINED, "paper_window", paste(a, collapse = "_")); dir.create(out, recursive = TRUE, showWarnings = FALSE)
w <- readRDS(file.path(src, "weekly_aggregation_v3.rds"))
w <- w[w$week >= as.Date("2021-01-03") & w$week <= as.Date("2025-11-23"), ]
stopifnot("not 256 weeks" = length(unique(w$week)) == 256)
WEEKLY_FILE <- file.path(out, "weekly_aggregation_v3.rds"); saveRDS(w, WEEKLY_FILE)
link <- file.path(out, "cleaned_posts_v3.rds"); if (!file.exists(link)) stopifnot(file.symlink(file.path(src, "cleaned_posts_v3.rds"), link))
COUNTRY <- "IT"; pdf(NULL)
if (a[1] == "bp") {
  EXPECT <- NULL; FIG_DIR <- out                       # the paper's dates are not required here
  source("breakpoint_sensitivity.R")
} else {
  COMP_FILE <- file.path(src, "comparison_weekly_IT.rds"); if (file.exists("impute_fns.R")) source("impute_fns.R")
  source("its_meta_dates.R")
}
