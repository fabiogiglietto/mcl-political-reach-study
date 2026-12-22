# =============================================================================
# Main language of the comparison Pages (plan_it_v3.md, changes of 22 Dec 2026)
#
# Used by did_account.R for the Italian-only robustness check. Works on post
# text already collected: no MCL calls, no budget, no model download.
#
# A post counts if it has at least 10 words once links, mentions and hashtags
# are removed. Its language is the one with most function words out of six
# (Italian, English, Spanish, French, Portuguese, German); at least two are
# needed and a tie is "unclear". Unclear posts do not count.
# A Page is "Italian" if at least half of its own posts with a known language,
# from before 10 October 2021, are Italian; "other" if fewer; "unknown" with
# fewer than 20 such posts.
# =============================================================================
LANG_WORDS <- list(
  it = "il gli di che è della dello degli delle dei nel nella nelle nei alla alle agli dal dalla sul sulla sulle non per sono più anche questo questa questi ci ma ha hanno siamo oggi tutti tutto nostro nostra dell nell sull dall ed",
  en = "the and of to is for with you this that our your we are on at it from be have will was my they what who",
  es = "el los las y por en es que nuestro nuestra más muy pero este esta hoy con del una su sus está",
  fr = "les des et est pour dans une vous nous avec sur au aux du ce cette qui pas plus notre votre sont",
  pt = "os não uma com você em mais são é do dos das ao na no nas nos por pra nosso nossa hoje muito que",
  de = "der die das und ist nicht mit für ein eine auf wir von zu den dem im sich auch sind heute")
LANG_WORDS <- lapply(LANG_WORDS, function(x) strsplit(x, " ")[[1]])

post_language <- function(text, min_words = 10L) {      # NA = too short, "unclear", or a language code
  x <- tolower(enc2utf8(ifelse(is.na(text), "", as.character(text))))
  x <- gsub("(https?://|www\\.)\\S+|[@#]\\S+", " ", x, perl = TRUE)
  w <- strsplit(trimws(gsub("[^\\p{L}]+", " ", x, perl = TRUE)), " +")
  n <- lengths(w); i <- rep(seq_along(w), n); w <- unlist(w)
  hits <- vapply(LANG_WORDS, function(d) as.numeric(tabulate(i[w %in% d], length(n))), numeric(length(n)))
  hits <- matrix(hits, nrow = length(n), dimnames = list(NULL, names(LANG_WORDS)))
  top <- max.col(hits, ties.method = "first"); best <- hits[cbind(seq_along(n), top)]
  out <- ifelse(best >= 2 & rowSums(hits == best) == 1, names(LANG_WORDS)[top], "unclear")
  out[n < min_words] <- NA
  out
}

page_language <- function(id, text, min_posts = 20L) {  # one row per Page
  l <- post_language(text); id <- as.character(id); ids <- unique(id)
  f <- factor(id, ids); known <- !is.na(l) & l != "unclear"
  n <- as.integer(table(f[known])); k <- as.integer(table(f[known & l == "it"]))
  data.frame(id = ids, n_known = n, share_it = ifelse(n > 0, k / n, NA),
             language = ifelse(n < min_posts, "unknown", ifelse(k / n >= .5, "Italian", "other")))
}
