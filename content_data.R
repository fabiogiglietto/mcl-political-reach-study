# =============================================================================
# Causal test B, step 1: the texts to classify (plan_it_v3.md)
#
# Runs in the SRE, R kernel. Makes NO MCL calls and spends no budget. Prints
# counts only. Reads the joined posts (join_v3.R) and writes, for
# classify_political.py, in CONTENT_HOME (home folder; post text stays in the SRE):
#   STEP <- "pool"  pool.csv   POOL_N random posts per group and year, from which
#                              the 600 posts to hand-code are drawn
#   STEP <- "all"   texts.csv  the posts to classify for the test
#
# Usable text: at least 5 words once links and mentions are removed (words in
# hashtags count). Text inside images and videos is not seen. Posts without
# usable text are excluded and counted, by group and period.
# PER_CELL (NULL = all posts): at most this many random posts per account and
# month, if classifying everything is too slow.
# =============================================================================
suppressMessages({library(dplyr); library(readr)}); options(width = 200)
if (!exists("STEP")) STEP <- "pool"
if (!exists("POSTS_FILE")) POSTS_FILE <- "/home/jovyan/itapol/v3/joined_to_2026-11-28/cleaned_posts_v3.rds"
if (!exists("CONTENT_HOME")) CONTENT_HOME <- "/home/jovyan/itapol/v3/content"
if (!exists("POOL_N")) POOL_N <- 700L
if (!exists("PER_CELL")) PER_CELL <- NULL
if (!exists("CONTENT_GROUPS")) CONTENT_GROUPS <- NULL                    # NULL = all four
stopifnot("STEP must be pool or all" = STEP %in% c("pool", "all"), "POSTS_FILE missing" = file.exists(POSTS_FILE))
dir.create(CONTENT_HOME, recursive = TRUE, showWarnings = FALSE)
OUT <- file.path(CONTENT_HOME, c(pool = "pool.csv", all = "texts.csv")[[STEP]])
if (file.exists(OUT)) stop(OUT, " exists already: posts drawn once are not drawn again. Move it away to start over")

clean_text <- function(x) {                                 # what the model reads
  x <- enc2utf8(ifelse(is.na(x), "", as.character(x)))
  x <- gsub("(https?://|www\\.)\\S+", " ", x, perl = TRUE)
  substr(trimws(gsub("[\\s\\x{00A0}]+", " ", x, perl = TRUE)), 1, 1500)
}
n_words <- function(x) {                                    # x already cleaned
  x <- gsub("@\\S+", " ", x, perl = TRUE)
  w <- trimws(gsub("[^\\p{L}]+", " ", x, perl = TRUE)); ifelse(w == "", 0L, lengths(strsplit(w, " ", fixed = TRUE)))
}
period_of <- function(d) cut(as.Date(d), as.Date(c("2020-01-05", "2021-10-10", "2025-01-05", "2100-01-01")),
                             labels = c("baseline", "policy", "post"), right = FALSE)

p <- readRDS(POSTS_FILE)
need <- c("id", "week", "date", "main_list", "surface.id", "post_owner.id", "text")
if (length(m <- setdiff(need, names(p)))) stop("POSTS_FILE lacks ", paste(m, collapse = ", "))
p <- as.data.frame(p)[!is.na(p$post_owner.id) & p$post_owner.id == p$surface.id, need]; invisible(gc())
if (!is.null(CONTENT_GROUPS)) p <- p[p$main_list %in% CONTENT_GROUPS, ]
stopifnot("duplicate post IDs" = !anyDuplicated(p$id))
p$date <- as.Date(p$date); p$period <- period_of(p$date); p$raw <- p$text; p$text <- clean_text(p$text)
k <- n_words(p$text); p$status <- ifelse(p$text == "", "no text", ifelse(k < 5, "under 5 words", "usable"))
cat("Own posts by group and period, and share by text status (%):\n")
tab <- p |> group_by(main_list, period) |> summarise(posts = n(), usable = round(100 * mean(status == "usable"), 1),
  short = round(100 * mean(status == "under 5 words"), 1), none = round(100 * mean(status == "no text"), 1), .groups = "drop")
print(as.data.frame(tab), row.names = FALSE)
saveRDS(tab, file.path(CONTENT_HOME, paste0("text_status_", STEP, ".rds")))
p <- p[p$status == "usable", ]

set.seed(c(pool = 20261223, all = 20261224)[[STEP]])
p <- p[sample.int(nrow(p)), ]; p$year <- format(p$date, "%Y")
if (STEP == "pool") {
  p <- p[!duplicated(tolower(p$text)), ]                    # the same text never enters both halves
  p <- p |> group_by(main_list, year) |> slice_head(n = POOL_N) |> ungroup()
  out <- p |> transmute(id = as.character(id), group = main_list, year, text, raw)
  print(table(out$group, out$year))
} else {
  if (!is.null(PER_CELL)) p <- p |> group_by(surface.id, format(date, "%Y-%m")) |> slice_head(n = PER_CELL) |> ungroup()
  out <- p |> arrange(main_list != "MPs_Reelected", main_list) |> transmute(id = as.character(id), group = main_list, text)      # main group first
  print(table(out$group))
}
write_csv(out, OUT); cat("Saved", nrow(out), "posts,", n_distinct(out$text), "different texts, in", OUT, "\n")
