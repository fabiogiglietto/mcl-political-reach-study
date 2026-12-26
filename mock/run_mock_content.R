# Offline test of causal test B on made-up posts: texts, coding page, classifier
# (stand-ins for the models), go / no-go rule and the model of views.
# Run from the repository root:  Rscript mock/run_mock_content.R [effect|null|nogo]
# Without an argument the parts run in parallel. Writes only to a temporary directory.
.libPaths(c("~/R/lib", .libPaths())); PART <- commandArgs(trailingOnly = TRUE)[1]; PARTS <- c("effect", "null", "nogo")
if (is.na(PART)) {
  st <- unlist(parallel::mclapply(PARTS, function(p) { f <- tempfile(); r <- system2("Rscript", c("mock/run_mock_content.R", p), stdout = f, stderr = f)
    l <- readLines(f); cat(if (r) l else grep("^(PASS|FAIL|####)", l, value = TRUE), sep = "\n"); r }, mc.cores = 3))
  if (any(st != 0)) { cat("\nFAILED:", PARTS[st != 0], "\n"); quit(status = 1) }
  cat("\nAll parts passed\n"); quit(status = 0)
}
stopifnot(PART %in% PARTS); suppressMessages({library(dplyr); library(readr)}); cat("####", PART, "\n")
check <- function(cond, what) { cat(if (isTRUE(cond)) "PASS" else "FAIL", "-", what, "\n"); if (!isTRUE(cond)) quit(status = 1) }
d <- tempfile("content"); CONTENT_HOME <- file.path(d, "home"); CONTENT_SHARED <- file.path(d, "shared"); dir.create(CONTENT_SHARED, recursive = TRUE); FIG_DIR <- d
py <- function(step, q = 2.2) { o <- suppressWarnings(system2("python3", c("mock/run_mock_classify.py", d, step, q), stdout = TRUE, stderr = TRUE)); s <- attr(o, "status"); list(out = o, ok = is.null(s) || s == 0) }

# --- Made-up posts: 40 accounts in the main group, 12 in each other ------------------
set.seed(c(effect = 1, null = 2, nogo = 3)[[PART]]); G <- c("MPs_Reelected", "MPs_New", "Prominent_Politicians", "Extremists")
A <- data.frame(g = rep(G, c(40, 12, 12, 12))); A$id <- sprintf("%.0f", 61550000000000 + seq_len(nrow(A))); A$fe <- rnorm(nrow(A)); A$share <- runif(nrow(A), .5, .9)
n <- 60000L; a <- sample(nrow(A), n, TRUE, prob = ifelse(A$g == G[1], 1, 1.5)); day <- as.Date("2020-01-05") + sample.int(2520, n, TRUE) - 1L
truth <- runif(n) < A$share[a]; pol <- day >= as.Date("2021-10-10") & day < as.Date("2025-01-05"); post <- day >= as.Date("2025-01-05")
eff <- if (PART == "null") 0 else log(.6)
acc <- matrix(rnorm(nrow(A) * 90, 0, .4), nrow(A)); mon <- as.integer(format(day, "%Y")) * 12L + as.integer(format(day, "%m")) - 24240L
P <- data.frame(id = sprintf("%.0f", 1e15 + seq_len(n)), date = day, week = day - as.integer(format(day, "%w")), main_list = A$g[a], surface.id = A$id[a], post_owner.id = A$id[a],
  content_type = sample(c("photos", "videos", "links"), n, TRUE),
  text = paste0(ifelse(truth, "Oggi il governo ha votato, \"legge\" n. ", "Buon compleanno, che bella \u00e8 la festa \U0001F389 n. "), seq_len(n), "\nTutti insieme, grazie https://x.it/", seq_len(n)),
  statistics.views = round(exp(9 + A$fe[a] + acc[cbind(a, mon)] - .8 * pol + .2 * truth + eff * truth * pol + rnorm(n, 0, .8))))      # -.8: whole accounts fall
P$text[1:300] <- NA; P$text[301:500] <- "Grazie! https://x.it/abc"; P$post_owner.id[501:900] <- "someone else"
POSTS_FILE <- file.path(d, "cleaned_posts_v3.rds"); saveRDS(P, POSTS_FILE)

# --- 1. Texts --------------------------------------------------------------------------
STEP <- "pool"; source("content_data.R"); pool <- read_csv(file.path(CONTENT_HOME, "pool.csv"), col_types = cols(.default = "c"))
check(all(table(pool$group, pool$year) <= 700) && !any(pool$id %in% P$id[1:900]) && !any(grepl("http", pool$text)), "pool: own posts with usable text only, links removed, at most 700 per group and year")
i <- match(pool$id, P$id); check(!anyNA(i) && identical(pool$raw, P$text[i]), "IDs, quotes, accents and line breaks survive the file")
check(inherits(try(source("content_data.R"), silent = TRUE), "try-error"), "a pool is not drawn twice")
if (PART == "effect") { u <- py("unit"); cat(u$out, sep = "\n"); check(u$ok, "statistics of classify_political.py") }

# --- 2. The 600 posts and the coding page ------------------------------------------------
r <- py("draw"); if (!r$ok) cat(r$out, sep = "\n"); check(r$ok, "600 posts drawn")
g <- read_csv(file.path(CONTENT_SHARED, "gold.csv"), col_types = cols(weight = "d", .default = "c"))
check(nrow(g) == 600 && !anyDuplicated(g$id) && all(table(g$who) == c(225, 225, 150)) && all(table(g$half) == 300) && all(table(g$who, g$half)["both", ] == 75), "150 for both, 225 for each alone; halves of 300, 75 common posts in each")
check(diff(range(tapply(g$weight, paste(g$group, g$year), sum))) < 1e-9, "weights: every group and year counts the same")
check(!py("draw")$ok, "they are not drawn twice"); check(!py("agree")$ok, "no agreement before the coding is finished")
source("gold_tool.R"); t1 <- gold_data(CONTENT_SHARED, 1); h <- gold_html(CONTENT_SHARED, 1, "x/y")
check(length(t1$posts) == 375 && identical(sort(names(t1$posts[[1]])), c("hint", "id", "text")) && all(vapply(t1$posts, `[[`, "", "hint") == ""), "a coder's page has 375 posts and only their text")
check(length(gregexpr("</script>", h, fixed = TRUE)[[1]]) == 1 && !grepl("__DATA__|__UID__", h), "the page is complete")
if (nzchar(Sys.getenv("PAGE_DIR"))) { writeLines(paste0("<!doctype html><meta charset=utf-8>", h), file.path(Sys.getenv("PAGE_DIR"), "gold.html"), useBytes = TRUE) }
true_code <- function(id) ifelse(truth[match(id, P$id)], "political", "not"); flip <- c(political = "not", not = "political")
code_file <- function(k, id, code) write_csv(data.frame(id = id, code = code, note = "", coded_at = "2027-01-10T10:00:00Z"), file.path(CONTENT_SHARED, sprintf("gold_coder%d.csv", k)))
err <- if (PART == "nogo") .02 else .03
for (k in 1:2) { id <- g$id[g$who %in% c("both", k)]; z <- true_code(id); w <- runif(length(id)) < err; z[w] <- flip[z[w]]; code_file(k, id, unname(z)) }
r <- py("agree"); cat(r$out, sep = "\n"); check(r$ok && !py("develop")$ok, "agreement is reported; nothing is developed before the differences are settled")
t3 <- gold_data(CONTENT_SHARED, 3); id3 <- vapply(t3$posts, `[[`, "", "id"); check(length(id3) > 0 && all(id3 %in% g$id[g$who == "both"]) && all(grepl("Coder 1", vapply(t3$posts, `[[`, "", "hint"))), "the settling page shows only posts coded differently, with both codes")
code_file(3, id3, unname(true_code(id3)))

# --- 3. Classifier and rule -----------------------------------------------------------------
Q <- if (PART == "nogo") .8 else 4
check(!py("test", Q)$ok && !py("classify", Q)$ok, "no test before development, no classification before the test")
r <- py("develop", Q); cat(r$out, sep = "\n"); check(r$ok, "a candidate and a threshold are chosen on the development half")
r <- py("test", Q); cat(r$out, sep = "\n"); check(r$ok && !py("test", Q)$ok, "the test half is used once")
res <- jsonlite::fromJSON(file.path(CONTENT_SHARED, "result.json"))
STEP <- "all"; source("content_data.R")
if (PART == "nogo") {
  check(!res$go && res$test_f1 < .8, "a weak classifier is a no go"); check(!py("classify", Q)$ok, "and nothing is classified")
  write_csv(data.frame(id = P$id[1], score = 1, political = 1), file.path(CONTENT_HOME, "labels.csv"))
  check(grepl("NO GO", tryCatch(source("content_test.R"), error = conditionMessage)), "and the test of views does not run"); quit(status = 0)
}
check(res$go && res$n_test == 300, "a good classifier is a go"); check(py("time", Q)$ok, "speed is measured")
r <- py("classify", Q); cat(r$out, sep = "\n"); lab <- read_csv(file.path(CONTENT_HOME, "labels.csv"), col_types = cols(id = "c"))
check(r$ok && nrow(lab) == n - 900 && mean(lab$political == truth[match(lab$id, P$id)]) > .9, "every usable post gets a label")

# --- 4. The model of views ----------------------------------------------------------------------
source("content_test.R"); m <- content$main
if (PART == "effect") {
  check(m$p1 < .001 && m$e1 < log(.6) * .7 && m$e1 > log(.6) * 1.1, "H1 finds the planted loss of political posts (somewhat smaller, because of classification errors)")
  check(m$p2 < .001 && m$e2 > 0 && grepl("AGREES", content$verdict), "H2 finds the recovery; verdict: B agrees")
  check(nrow(content$robustness) == 7 && nrow(content$replications) == 3 && content$pretrend_p > .001 && file.exists(file.path(d, "figC2_content_IT.png")), "robustness, the other groups and the figure are there")
} else check(abs(m$e1) < .06 && grepl("DOES NOT", content$verdict), "a fall of whole accounts alone is not taken for an effect on political posts")
