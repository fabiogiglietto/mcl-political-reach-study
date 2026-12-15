# =============================================================================
# Comparison-Page frame from Wikidata + 2020 Wikipedia pageviews (IT and BR)
# R3.9, "When Platforms Demote Politics", Media and Communication 13549
#
# Runs OUTSIDE the SRE (public data only: Wikidata and Wikimedia pageviews).
# Same procedure for both countries:
#   1. Wikidata items with a Facebook username (P2013) tied to the country:
#      people by citizenship (P27), everything else by country (P17).
#   2. Flags: political (occupation, office held, political/government type),
#      news (news/media types), dead or dissolved.
#   3. Popularity before the study window: total 2020 pageviews of the item's
#      article on the country's Wikipedia (it / pt).
#   4. Family of each imported Page (music, sport, entertainment, brand,
#      culture, or screen/drop) from occupation or type: the classification
#      that replaces most of the hand screen.
#   5. Output: the full candidate table, and a producer-list import file
#      (one column "Producer URL", max 1,000 rows) of the eligible candidates
#      ranked by 2020 pageviews, for the Content Library UI.
# =============================================================================

.libPaths(c("~/R/lib", .libPaths()))
suppressMessages({library(httr2); library(jsonlite); library(dplyr); library(tidyr)
                  library(purrr); library(readr); library(stringr)})

OUT_DIR <- "data/frame"
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)
UA <- "mcl-comparison-frame/0.2 (https://github.com/fabiogiglietto/mcl-political-reach-study; academic research) httr2"
COUNTRIES <- tibble(code = c("IT", "BR"), qid = c("Q38", "Q155"), wiki = c("it", "pt"))
IMPORT_MAX <- 1000L

# --- Wikidata ------------------------------------------------------------------
sparql <- function(query) {
  resp <- request("https://query.wikidata.org/sparql") |>
    req_url_query(query = query, format = "json") |>
    req_user_agent(UA) |>
    req_timeout(300) |>
    req_retry(max_tries = 5, backoff = function(i) 20 * i,
              is_transient = function(r) resp_status(r) %in% c(429, 500, 502, 503, 504)) |>
    req_perform()
  b <- resp_body_json(resp, simplifyVector = FALSE)$results$bindings
  if (!length(b)) return(tibble())
  map(b, \(row) map(row, "value")) |> bind_rows()
}
qid_of <- function(uri) sub(".*/", "", uri)

base_query <- function(cqid, wiki, humans) {
  link <- if (humans) sprintf("wdt:P31 wd:Q5 ; wdt:P27 wd:%s", cqid) else sprintf("wdt:P17 wd:%s", cqid)
  sprintf('SELECT ?i ?fb ?label ?article WHERE {
  ?i wdt:P2013 ?fb ; %s .
  OPTIONAL { ?article schema:about ?i ; schema:isPartOf <https://%s.wikipedia.org/> . }
  OPTIONAL { ?i rdfs:label ?label . FILTER(LANG(?label) = "%s") }
}', link, wiki, wiki)
}

attr_query <- function(qids) sprintf('SELECT ?i ?p31 ?p106 ?p39 ?dead ?gone WHERE {
  VALUES ?i { %s }
  OPTIONAL { ?i wdt:P31 ?p31 }
  OPTIONAL { ?i wdt:P106 ?p106 }
  BIND(EXISTS { ?i wdt:P39 ?x } AS ?p39)
  BIND(EXISTS { ?i wdt:P570 ?d } AS ?dead)
  BIND(EXISTS { ?i wdt:P576 ?g } AS ?gone)
}', paste0("wd:", qids, collapse = " "))

label_query <- function(qids) sprintf('SELECT ?c ?l WHERE {
  VALUES ?c { %s } ?c rdfs:label ?l . FILTER(LANG(?l) = "en") }', paste0("wd:", qids, collapse = " "))

in_batches <- function(x, n, f) split(x, ceiling(seq_along(x) / n)) |> map(f) |> bind_rows()

# --- Classification rules (applied to English class labels) -----------------
POLITICAL_OCC  <- "politician|diplomat|activist|trade unionist|political|statesman|civil servant|mayor|senator|deputy|minister"
POLITICAL_TYPE <- "political party|political organi[sz]ation|political movement|government|ministry|municipality|comune|city of|^city$|region of|state of|federative unit|parliament|legislat|public body|public agency|government agency|embassy|trade union|think tank|electoral|election|campaign"
NEWS_TYPE      <- "newspaper|news|magazine|periodical|journal|television channel|television station|television network|radio station|radio network|broadcaster|news agency|media company|press agency|website"

# --- Family of each imported Page (public Wikidata, no Meta data) ------------
# Replaces most of the hand screen. People are classified by occupation (P106),
# everything else by type (P31); the first matching rule wins. A family of
# music, sport, entertainment, brand or culture is kept automatically (unless
# its Facebook categories say otherwise, comparison_pages_v2.R step 3); "drop"
# is excluded; "screen" (news anchors, academics, universities, public bodies,
# places, unclassifiable items) is excluded unless a hand screen is run.
# Wikidata often lists entertainers as "journalist": a journalist with a
# music, sport or acting occupation takes that family, one without goes to screen.
WD_DROP_OCC  <- "pundit|opinionist|opinion journalist|political|activist|trade unionist|priest|bishop|cardinal|theologian|missionary|religious|\\bnun\\b|friar|monk|preacher|pastor"
OCC_NEWS     <- "journalist|columnist|correspondent|anchor|talk show host|commentator|reporter|editor"
OCC_STRONG_ENT <- "actor|actress|model|showgirl|comedian|film director|dancer|chef|cook|pornographic|youtuber|influencer|cabaret|showman|magician"
OCC_SPORT  <- "football|soccer|athlete|racer|racing|skier|ski |tennis|cyclist|boxer|basketball|volleyball|swimmer|fencer|coach|team manager|rugby|golfer|sprinter|runner|jumper|thrower|gymnast|skater|rower|sailor|climber|wrestler|martial|judoka|karateka|chess|referee|sports|sportsperson|cross-country|biathlete|triathlete|canoeist|cue sports|snowboarder|motorcyclist|pilot|equestrian|water polo|handball|bobsledder|luger|archer|shooter|weightlifter|pentathlete|diver|fighter|kickboxer|futsal|beach soccer|rally driver|driver"
OCC_MUSIC  <- "singer|musician|rapper|composer|songwriter|disc jockey|pianist|guitarist|conductor|recording artist|record producer|liedermacher|drummer|bassist|violinist|cellist|saxophonist|trumpeter|organist|keyboardist|vocalist|music|lyricist|cantautore|tenor|soprano|baritone|mezzo|opera|band|beatboxer|dj\\b"
OCC_SCREEN <- "actor|actress|presenter|television|radio personality|radio host|model|showgirl|comedian|director|screenwriter|film producer|dancer|cabaret|showman|chef|cook|pornographic|entertainer|impressionist|magician|stuntperson|youtuber|influencer|streamer|tiktoker|cartoonist|comics artist|animator|illustrator|photographer|fashion designer|stylist|socialite|beauty pageant|reality|cosplayer|ballet|choreographer|clown|circus|ventriloquist|voice|dubber|animator|video game|gamer"

TYPE_DROP   <- "nonprofit|non-profit|not-for-profit organi|charit|aid agency|humanitarian|environmental|labor union|trade union|catholic|religious|christian|church|diocese|parish|order\\b|congregation|confraternit|mendicant|monaster|abbey|sanctuary|advocacy|consumer organi|consumers|lobby|armed forces|military|\\barmy\\b|\\bnavy\\b|air force|police|gendarmerie|law enforcement|coast guard|human rights|\\bngo\\b|government agency|public agency|regulatory|authority\\b|party"
TYPE_AMBIG  <- "foundation|institute|educational institution|university|college|school|academy|hospital|istituti di ricovero|research institute|research center|scientific|archive|library|frazione|gated community|archaeological site|city|town|village|region|province|neighborhood|square|street|park|national park|protected area|island|mountain|lake|beach|church building|cathedral|basilica|palace|castle|building|monument|heritage|airport|aerodrome|station|rail|metro|public transport|port\\b|hospital|exhibition|world's fair|expo|award|prize|group of awards|competition$"
TYPE_SPORT  <- "football|soccer|sport|\\bteam\\b|league|racing|formula one|\\bclub\\b|race track|racetrack|stadium|venue|circuit|tournament|championship|\\bcup\\b|grand prix|\\brally\\b|giro d|olympic games|winter games|marathon|motorsport|basketball|volleyball|rugby|cycling|tennis|golf"
TYPE_MUSIC  <- "musical group|\\bband\\b|\\bduo\\b|\\btrio\\b|quartet|orchestra|choir|boy band|girl group|rock group|samba school|record label"
TYPE_BRAND  <- "business|enterprise|company|chain|manufacturer|brand|trademark|fashion|bank|insurance|operator|store|shop|retail|supermarket|brick and mortar|producer|brewery|winery|chocolat|food|restaurant|hotel|perfume|label|holding|credit|financial|utility|energy|telecom|airline|cruise|car\\b|automobile|motorcycle|bicycle|design|confectioner|bakery|dairy|coffee|pasta|beverage|drink|water|mineral|cosmetic|jewel|watch|eyewear|toy|furniture|appliance|electronics|software|internet|website|mobile|app\\b|video game|game developer|lottery|betting|gambling|outlet|mall|shopping|e-commerce|logistics|courier|delivery|shipping|ferry|railway company|transport company|construction|engineering|aerospace|defense|steel|tyre|tire|cooperative|franchise|marketplace|platform|startup|consultancy|agency\\b"
TYPE_CULTURE <- "museum|gallery|publisher|publishing|film studio|film distributor|production company|theatre|theater|opera house|festival|cinema|record company|comics|magazine publisher|orchestra|choir|band\\b|musical group|music group|concert|amusement park|theme park|zoo|aquarium|nightclub|discotheque|circus|comic convention|convention|fair\\b|television program|television series|film\\b|radio program|podcast|book|bookstore|library chain"

wd_family <- function(source, occupations, types) {
  o <- tolower(coalesce(occupations, "")); t <- tolower(coalesce(types, ""))
  case_when(
    source == "person" & str_detect(o, WD_DROP_OCC)  ~ "drop",
    source == "person" & str_detect(o, OCC_NEWS) &
      !str_detect(o, paste(OCC_SPORT, OCC_MUSIC, OCC_STRONG_ENT, sep = "|")) ~ "screen",
    source == "person" & str_detect(o, OCC_SPORT)    ~ "sport",
    source == "person" & str_detect(o, OCC_MUSIC)    ~ "music",
    source == "person" & str_detect(o, OCC_SCREEN)   ~ "entertainment",
    source == "person"                               ~ "screen",
    str_detect(t, TYPE_DROP)    ~ "drop",
    str_detect(t, "samba school") ~ "music",
    str_detect(t, TYPE_AMBIG)   ~ "screen",
    str_detect(t, TYPE_SPORT)   ~ "sport",
    str_detect(t, TYPE_MUSIC)   ~ "music",
    str_detect(t, TYPE_CULTURE) ~ "culture",
    str_detect(t, TYPE_BRAND)   ~ "brand",
    TRUE ~ "screen")
}

# --- Pageviews -------------------------------------------------------------------
# Resumable: results are kept in data/frame/pageviews_{code}.rds (title,
# pageviews_2020, status) and saved after every chunk. A rerun fetches only
# titles not yet answered with 200 or 404; failures are left out of the cache
# and retried next time. Stop with Ctrl-C at any point without losing work.
PV_CHUNK <- 200L

pageview_req <- function(t, wiki) request(sprintf(
  "https://wikimedia.org/api/rest_v1/metrics/pageviews/per-article/%s.wikipedia/all-access/user/%s/monthly/20200101/20201231",
  wiki, URLencode(t, reserved = TRUE))) |>
  req_user_agent(UA) |> req_timeout(60) |>
  # 429 and 5xx are retried (honouring Retry-After); 404 = no views, kept as NA
  req_retry(max_tries = 4, backoff = function(i) 5 * i,
            is_transient = \(r) resp_status(r) %in% c(429, 500, 502, 503, 504)) |>
  req_error(is_error = \(r) resp_status(r) >= 400 && resp_status(r) != 404) |>
  req_throttle(capacity = 10, fill_time_s = 1)   # <= 10 requests a second

pageviews_2020 <- function(titles, wiki, code) {
  cache <- file.path(OUT_DIR, sprintf("pageviews_%s.rds", code))
  done <- if (file.exists(cache)) readRDS(cache) else
    tibble(title = character(), pageviews_2020 = numeric(), status = integer())
  todo <- setdiff(titles, done$title)
  cat("pageviews cached:", sum(titles %in% done$title), "| to fetch:", length(todo), "\n")
  flush.console()
  chunks <- split(todo, ceiling(seq_along(todo) / PV_CHUNK))
  for (k in seq_along(chunks)) {
    ch <- chunks[[k]]
    resps <- req_perform_parallel(map(ch, \(t) pageview_req(t, wiki)), max_active = 2,
                                  on_error = "continue", progress = FALSE)
    ok <- map_lgl(resps, \(r) inherits(r, "httr2_response"))
    got <- tibble(
      title = ch[ok],
      status = map_int(resps[ok], resp_status),
      pageviews_2020 = map_dbl(resps[ok], \(r) if (resp_status(r) != 200) NA_real_ else
        sum(map_dbl(resp_body_json(r)$items, "views"))))
    done <- bind_rows(done, got)
    saveRDS(done, cache)
    cat(sprintf("chunk %d/%d: %d ok, %d failed | cached %d/%d\n", k, length(chunks),
                sum(ok), sum(!ok), sum(titles %in% done$title), length(titles)))
    flush.console()
    if (mean(!ok) > 0.5) { cat("mostly failing - pausing 60 s\n"); Sys.sleep(60) }
  }
  missing <- sum(!titles %in% done$title)
  if (missing) warning(missing, " titles still without an answer; rerun to retry them")
  done |> filter(title %in% titles) |> select(title, pageviews_2020)
}

# --- Build one country -------------------------------------------------------
build_country <- function(code, qid, wiki) {
  cat("\n==", code, "==\n"); flush.console()
  cache <- file.path(OUT_DIR, sprintf("wikidata_%s_items.rds", code))
  if (file.exists(cache)) { cand <- readRDS(cache); cat("Wikidata part from cache\n") } else {
  h <- sparql(base_query(qid, wiki, humans = TRUE))  |> mutate(source = "person")
  o <- sparql(base_query(qid, wiki, humans = FALSE)) |> mutate(source = "other")
  cand <- bind_rows(h, o) |>
    mutate(qid = qid_of(i)) |>
    select(qid, fb, label = any_of("label"), article = any_of("article"), source) |>
    distinct()
  # an item found by both queries is a person
  cand <- cand |> group_by(qid, fb) |>
    summarise(label = first(na.omit(label)), article = first(na.omit(article)),
              source = if ("person" %in% source) "person" else "other", .groups = "drop")
  cat("items:", n_distinct(cand$qid), "| usernames:", nrow(cand), "\n"); flush.console()

  items <- unique(cand$qid)
  at <- in_batches(items, 200, \(b) sparql(attr_query(b)))
  at <- at |> mutate(qid = qid_of(i), p31 = qid_of(p31), p106 = qid_of(p106))
  classes <- unique(na.omit(c(at$p31, at$p106)))
  labs <- in_batches(classes, 300, \(b) sparql(label_query(b))) |>
    transmute(c = qid_of(c), l = tolower(l)) |> distinct(c, .keep_all = TRUE)
  lab <- \(x) labs$l[match(x, labs$c)]

  flags <- at |>
    mutate(p31_l = lab(p31), p106_l = lab(p106)) |>
    group_by(qid) |>
    summarise(
      types        = paste(sort(unique(na.omit(p31_l))), collapse = "; "),
      occupations  = paste(sort(unique(na.omit(p106_l))), collapse = "; "),
      office_held  = any(p39 == "true"),
      dead         = any(dead == "true"),
      dissolved    = any(gone == "true"),
      .groups = "drop") |>
    mutate(
      political_occ  = str_detect(occupations, POLITICAL_OCC),
      political_type = str_detect(types, POLITICAL_TYPE),
      news           = str_detect(types, NEWS_TYPE),
      political      = political_occ | political_type | office_held)

  cand <- cand |> left_join(flags, by = "qid") |>
    mutate(title = ifelse(is.na(article), NA_character_,
                          URLdecode(sub("^https://[a-z]+\\.wikipedia\\.org/wiki/", "", article))))
  saveRDS(cand, cache) }

  titles <- unique(na.omit(cand$title))
  cat("articles on", wiki, "wikipedia:", length(titles), "- fetching 2020 pageviews\n"); flush.console()
  pv <- pageviews_2020(titles, wiki, code)
  cand <- cand |> left_join(pv, by = "title") |>
    mutate(country = code,
           url = paste0("https://www.facebook.com/", fb),
           valid_url = !str_detect(fb, "^groups/| "),
           eligible = !political & !news & !dead & !dissolved & valid_url & !is.na(pageviews_2020)) |>
    arrange(desc(pageviews_2020))

  write_csv(cand, file.path(OUT_DIR, sprintf("wikidata_%s_candidates.csv", code)), na = "")
  imp <- cand |> filter(eligible) |> distinct(url, .keep_all = TRUE) |> slice_head(n = IMPORT_MAX) |>
    mutate(family = wd_family(source, occupations, types))
  write_csv(tibble(`Producer URL` = imp$url),
            file.path(OUT_DIR, sprintf("producer_import_%s.csv", code)))
  # The ranking as R code, to paste into a notebook cell in the SRE (public
  # Wikidata usernames only; comparison_pages_v2.R step 3 ranks Pages by it).
  writeLines(c(sprintf("# %s: %d usernames ranked by 2020 %s.wikipedia pageviews (frame_wikidata.R, %s)",
                       code, nrow(imp), wiki, format(Sys.Date())),
               "RANK_USERNAMES <- c(",
               paste0('  "', imp$fb, '"', c(rep(",", nrow(imp) - 1), "")),
               ")",
               "# Wikidata family of each username, same order (frame_wikidata.R wd_family())",
               "RANK_FAMILY <- c(",
               paste0('  "', imp$family, '"', c(rep(",", nrow(imp) - 1), "")),
               ")"),
             file.path(OUT_DIR, sprintf("rank_%s.R", code)))
  print(count(imp, family, sort = TRUE))
  tibble(country = code, items = n_distinct(cand$qid), usernames = nrow(cand),
         people = sum(cand$source == "person"), with_article = sum(!is.na(cand$title)),
         with_pageviews = sum(!is.na(cand$pageviews_2020)),
         political = sum(cand$political, na.rm = TRUE), news = sum(cand$news, na.rm = TRUE),
         dead_or_dissolved = sum(cand$dead | cand$dissolved, na.rm = TRUE),
         eligible = sum(cand$eligible, na.rm = TRUE), in_import = nrow(imp),
         import_min_pageviews = min(imp$pageviews_2020))
}

summary <- pmap(COUNTRIES, build_country) |> bind_rows()
write_csv(summary, file.path(OUT_DIR, "frame_summary.csv"))
print(as.data.frame(summary))
cat("\nWikidata queried and pageviews fetched on", format(Sys.Date()), "\n")
