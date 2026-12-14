# Non-political comparison Pages for R3.9: procedure, version 2

14 December 2026, revised the same day after the SRE smoke test. Changes from v1 are listed in `review.md`, including the addendum on the revision. Scripts:
- `frame_wikidata.R` (step 0) runs outside the SRE on public data.
- `comparison_pages_v2.R` (steps 1–5) spends about 1,000 rows (the audit's post previews) and needs no hand coding except a 50-Page audit.
- `collect_v2.R` (steps 6–7) spends budget.

## Summary

The plan works in the Meta Content Library (MCL), API v6.0. We take Facebook Pages that were popular before the policy, measured outside Facebook, and keep those that public Wikidata records place in a clearly non-political family (music, sport, entertainment, brands, culture) and whose MCL categories agree. Ambiguous Pages are excluded rather than coded; two coders only audit a random 50 of the selected Pages. We collect their posts over each paper's window: Brazil 3 January 2021 to 27 December 2025, Italy 3 January 2021 to 29 November 2025 (UTC, complete weeks). The paper's analysis is then repeated on them, with one question: **did politicians lose more reach than comparable non-political Pages, relative to each group's own T0?**

Five design choices matter most:

- **The frame is built outside MCL, because MCL cannot list Pages without a keyword.** A posts search needs one of `q`, `link`, `post_ids` or `surface_ids`. A Pages search needs `q` or `page_ids`, even with country and category filters. Both fail with subcode 3790086, and the UI refuses a keyword-free search too [verified 2026-12-14]. The v1 frame, the most-viewed posts on random T0 days, is therefore not reachable. Instead:
  - We use Wikidata items tied to the country that have a Facebook username (P2013).
  - Political, news, dead and dissolved items are removed.
  - The rest are ranked by their 2020 Wikipedia pageviews, on it.wikipedia and pt.wikipedia.
  - The top 1,000 per country were imported as producer lists in the Content Library UI. MCL matched 831 for Brazil and 871 for Italy.
- **Select on popularity before T0, measured off Facebook.** 2020 pageviews are independent of Facebook's distribution, so selection does not use the outcome. The T0 baseline needs no split sample. Pages popular in 2020 can still lose attention later, which works *against* the paper.
- **A stated estimand.** The estimand is the difference between groups in the account-level log change from T0 (see "Analysis plan"). It differences out shocks that hit all Pages.
- **Budget decides n.** Families are filled round-robin in pageview order up to min(400,000 rows, 80% of headroom). For Italy that is 187 Pages (about 2,100 estimated rows each), far more than the 20–30 planned in v1: celebrity and brand Pages post less than assumed.
- **News is dropped from this revision.** Meta also cut news distribution, so news is a second treated group, not a control. Five large outlets would also cost about the whole weekly budget. The response letter must change accordingly.

The procedure was designed and first run on Italy (steps 1–5 on 14 December), and is reused unchanged for Brazil, the manuscript under review: only `COUNTRY`, `LIST_ID` and `data/frame/rank_BR.R` change. Brazil steps 1–5 run on Tuesday, collection on Wednesday, and the go/no-go stays on Friday 18 December. Italy is collected later, for the Italian paper.

## What MCL allows

Facts were checked against Meta's docs on 14 December 2026 (sources at the end) and, where marked **Verified**, measured in the SRE the same day. The smoke test used Italy, no jobs were submitted, and `total_usage` was unchanged throughout.

| Fact | Status | Detail |
| --- | --- | --- |
| A posts search with only `surface_types`, `surface_countries`, `lang`, `since`, `until` runs | **Verified: no** | Fails with 3790086, "Input at least one parameter [q, link, post_ids, surface_ids]". The same happens without `lang`, with `lang` as a list, and with the country alone. `q` alone runs |
| A Pages search with `categories` + `admin_countries` and no `q` | **Verified: no** | 3790086, requiring `q` or `page_ids`. With `q` added, it runs |
| The UI runs a keyword-free search (for an API search ID) | **Verified: no** | The UI requires a keyword |
| Producer lists: CSV import of `Producer URL`, ≤ 1,000 rows; an API list ID per list | **Verified** | BR `2026-12-14-ghue` (831 matched of 1,000), IT `2026-12-14-fqfl` (871 of 1,000). An ID is a snapshot: editing the list needs a new ID |
| Page lookups and estimates cost no budget; **post previews do** | **Verified (corrected)** | Page lookups and about 850 estimates left `total_usage` unchanged. Post previews count their returned rows: usage rose 4,000 → 6,000 after 150 five-post previews and 6,000 → 7,000 after 50 (14 Dec; reported in thousands). The cap read from `budgets` was 500,000 |
| `page_categories` | **Verified** | A list of plain strings, as labels (spaces, mixed case) |
| `categories` filter value format | **Verified** | The label exactly as returned. An UPPER_SNAKE form fails with 3790009, "Unsupported filtering option". Not used now, since it needs `q` |
| `page_transparency{has_run_political_ads}` | **Verified** | Served; parses as logical |
| `creation_time` format; `since`/`until` window | **Verified** | `YYYY-MM-DDTHH:MM:SS+HH:MM`; the UNIX-seconds window was respected |
| Surface IDs | **Verified** | 15–16 digits, character after the ID-safe parser |
| The paper's `fields` string returns `statistics.views`, `surface.id`, `creation_time` | **Verified** | Positive control, 5 rows, none missing |
| Estimate fields | **Verified** | `estimated_results`, `expected_complete` |
| `since`/`until` are UTC and inclusive | Confirmed (docs) | "created on or after / on or before"; "based on UTC". Scripts send UNIX seconds and still filter `creation_time` |
| At most 1,000 results per sync search; `limit` ≤ 100 | Confirmed (docs; skill) | |
| `views` withheld below 100 | Confirmed, nuanced | "Only posts with more than 100 views display the view count." Lifetime counts at the last refresh |
| `page_ids` ≤ 250, `post_ids` ≤ 250 | Confirmed (docs) | |
| 60 sync calls/min; 1 async query/min; rolling 7-day budget shared by UI and API | Confirmed (docs) | Read `max_usage_limit` from `budgets` |
| 100,000 rows per async query | Confirmed (docs) | |
| 100 concurrent SNAPSHOT jobs; no job survives the monthly wipe | From the skill (verified 2026-09-02) | `collect_v2.R` enforces both |

## Procedure

Step 0 is `frame_wikidata.R`, outside the SRE. Steps 1 to 5 run in `comparison_pages_v2.R` and cache to disk, so a rerun repeats nothing. Steps 6 and 7 are `collect_v2.R`.

0. **Frame, outside the SRE.** Done on 14 December.
   - **Sources:** Wikidata items with a Facebook username (P2013). People are included by citizenship (P27) and other items by country (P17).
   - **Flags:**
     - *political*: occupation, office held (P39), or a party, government, agency, union or similar type;
     - *news*: a news or media type;
     - *dead or dissolved*: P570 or P576.
   - **Ranking:** total 2020 pageviews of the item's it/pt Wikipedia article.
   - **Exclusions:** URLs that are Groups or contain spaces.
   - **Family** of each imported Page, from Wikidata occupation (people) or type (other items), first matching rule wins: music, sport, entertainment, brand, culture; *drop* (pundits and opinionists, clergy, armed forces and police, unions, charities and advocacy, parties); *screen* (news anchors and other journalists without a music, sport or acting occupation, academics, universities, hospitals, public bodies, places, anything unclassified). Rules in `frame_wikidata.R` (`wd_family()`).
   - **Output:** the top 1,000 eligible per country, imported in the Content Library UI as a producer list, with an API list ID generated for each. `rank_{IT,BR}.R` holds the ranking (`RANK_USERNAMES`) and the families (`RANK_FAMILY`) as R code for a notebook cell.

   | | Italy | Brazil |
   | --- | --- | --- |
   | Wikidata items with a Facebook username | 9,125 | 7,030 |
   | with 2020 pageviews | 4,162 | 4,013 |
   | eligible | 3,069 | 2,909 |
   | imported | 1,000 | 1,000 |
   | matched by MCL | 871 | 831 |
   | Wikidata family of the 1,000: music / sport / entertainment / brand / culture | 275 / 199 / 154 / 169 / 22 | 310 / 183 / 201 / 117 / 15 |
   | screen / drop | 143 / 38 | 144 / 30 |

   The URLs MCL did not match are in `data/frame/not_found_{IT,BR}.csv`; most are renamed or deleted Pages.
1. **Read the list.** `lists/producers/{LIST_ID}`. Only Pages are kept; profiles are counted.
2. **Page metadata.** `facebook/pages/preview` with `page_ids` in batches of 100, including `page_transparency{has_run_political_ads}`. Pages that are not returned are counted, not silently lost.
3. **Rank and classify, no hand coding.**
   - **Rank:** Pages are matched to the ranking by username, ignoring case. Unmatched Pages (old-style or numeric URLs) have no family and are excluded, and counted.
   - **Drop** if the Wikidata family is *drop*, or any MCL category is on the drop list or matches the drop pattern.
   - **Keep** if the Wikidata family is music, sport, entertainment, brand or culture and no MCL category is Comedian, TV Show, Talk Show or Interest.
   - **Exclude** everything else (Wikidata *screen*, those four categories, unmatched). Excluded Pages are counted in the flow diagram, not coded.
   - Pages that have run political or social-issue ads are kept and flagged; robustness (vii) drops them.
4. **Size and select**, free.
   - Read the headroom from `budgets`; the target is min(400,000, 0.8 × headroom), or `TARGET_ROWS` set in a cell.
   - Walk the kept Pages round-robin across families, highest 2020 pageviews first. Each Page is estimated per phase (4 calls) only when reached; a Page estimated at 0 in any phase is skipped and counted as a survivorship loss; the walk stops at the target, so no estimate is spent beyond it.
5. **Audit**, the only hand coding.
   - 50 Pages drawn at random (seed 20261214) from the selection, each with its five most-viewed T0 posts from a `surface_ids` search, which needs no keyword.
   - Two coders mark each Page *ok* or *political* in `audit.csv`, inside the SRE. Report the share flagged by either and by both coder, agreement and Cohen's kappa. Pages both coders flag are removed; `FINAL_IDS` is printed as code.
6. **Collect** with `collect_v2.R`:
   - a free positive control with the paper's exact `fields` string, which stops unless `statistics.views`, `surface.id` and `creation_time` come back;
   - Page × year chunks, split into quarters above 90,000;
   - a budget check;
   - SNAPSHOT jobs at 1 a minute, each written to a ledger before anything else, with a second guard on query names;
   - slots freed by deleting our own jobs once downloaded, only when 90 are active;
   - downloads in the same calendar month, with the required fields asserted again on the first file;
   - the window clipped and duplicates removed.
7. **Weekly series as in the paper.** UTC date and Sunday weeks, the same imputation functions (group "Comparison"), and the paper's activity filter applied to the collected posts.

## Classification rules

Two public sources decide, and both must agree; anything ambiguous is excluded, not coded. This trades some coverage (universities, public broadcasters' presenters, heritage sites) for a classification that is reproducible from public data and costs no coder time.

| Source | Keep | Drop | Exclude |
| --- | --- | --- | --- |
| Wikidata family (`frame_wikidata.R`) | music, sport, entertainment, brand, culture | pundits, opinionists, clergy, armed forces and police, unions, charities, advocacy groups, parties | journalists and news anchors without a music, sport or acting occupation; academics and scientists; universities, schools, hospitals, public bodies; places and monuments; unclassified |
| MCL categories (step 3) | — | Politician, Political Party/Organization/Candidate, Government Official/Organization, Public & Government Service, News & Media Website, Media/News Company, Newspaper, Magazine, Journalist, News Personality, TV Channel, Radio Station, Broadcasting & Media Production Company, Nonprofit Organization, NGO, Community Organization, Cause, Religious Organization, Church, plus a pattern for Portuguese and Italian forms | Comedian, TV Show, Talk Show, Interest |

Wikidata often lists entertainers as journalists (presenters, singers who wrote columns). A journalist with a music, sport or acting occupation takes that family; one without goes to exclude.

## Budget and timeline

- **Average per account.** 2,045,805 / 776 = 2,636 posts per account over the window.
- **Per Page.** A Page posting 10 times a day yields 10 × 1,820 = 18,200 rows.
- **Fit.** 20 such Pages is 364,000 rows. 30 fit only if they post about 7 times a day or less, so the target is a row ceiling, not a Page count.
- **Discovery** costs about 1,000 rows: estimates and Page lookups are free, the 50 audit previews are not [verified 2026-12-14].

| Day | Work | Budget |
| --- | --- | --- |
| Mon 14 Dec | Done: smoke test (Italy), step 0 for both countries, producer lists and API list IDs; Italy steps 1–4 and the audit sheet (187 Pages selected) | About 3,000 rows (post previews) |
| Tue 15 Dec | Brazil steps 1–4 (under an hour), step 5 audit (two coders, 50 Pages); `FINAL_IDS` pasted into a notebook cell. Measure σ (account-level log change) on the politicians | Previews and estimates |
| Wed 16 Dec | `collect_v2.R`: about 125 jobs at 1 a minute (about 2 hours to submit), then downloads the same day | ≤ 400,000 rows |
| Thu 17 Dec | Weekly series, estimand, event-study figure, format split; spare day for failed jobs | None |
| Fri 18 Dec | **Go/no-go.** Go if B1 is estimated with a CI and the figure is drawn; otherwise rebut with timing evidence | None |
| Sat 19 – Mon 21 Dec | Section 4.5, figure, response text, appendix (flow diagram from Wikidata to `FINAL_IDS`, kappa) | None |

Budget is reserved at submission, deleting a job does not refund it, and the window is rolling. A re-collection is therefore not possible before about 23 December. Step 6's assertions exist for this reason.

## Analysis plan

**Unit.** Each account *i* (716 politicians; *n* comparison Pages) and phase *p* ∈ {T1, T2, T3}. Views are imputed as in the paper. Weeks and phases are the paper's, imposed on both groups.

**Estimand.** For each account, d<sub>ip</sub> = log(mean views per post in *p*) − log(mean views per post in T0). The effect is

  Δ<sub>p</sub> = mean(d<sub>ip</sub> | politicians) − mean(d<sub>ip</sub> | comparison),

reported as the ratio exp(Δ<sub>p</sub>). This is a difference-in-differences on log account-phase means. Platform-wide shocks that hit both groups equally cancel. The headline is Δ<sub>T2</sub>. Δ<sub>T3</sub> is reported with the retrieval-age caveat (review S5).

**Test.** H0: Δ<sub>T2</sub> = 0, using a 95% bootstrap CI (10,000 draws). Politicians are resampled by account. Comparison Pages are resampled by family, then by Page within family, which respects the clustering. A Welch t-test is reported alongside. The prediction for attribution is Δ<sub>T2</sub> < 0 with the CI excluding 0. If the comparison Pages fall as much as the politicians (CI covering 0, with the comparison change near −1.5), attribution fails, and we will say so.

**Power.** At *n* = 25 the test is near-certain to separate a 78% drop from no drop. Against a 50% comparison drop, power is 0.65–0.90, depending on σ (review S7).

**Robustness**, each reported in one table:
- (i) within format: video vs. non-video posts;
- (ii) politicians restricted to Pages;
- (iii) with and without the activity filter;
- (iv) median rather than mean views per account-phase;
- (v) dropping the 10% of comparison Pages with the highest 2020 pageviews, the ones most exposed to regression from a 2020 peak;
- (vi) the share of comparison posts matching a political-term dictionary (Portuguese or Italian), as an aggregate;
- (vii) dropping the comparison Pages that have run political or social-issue ads.

**Descriptive.**
- An event-study figure: weekly log mean views per group, normalised to the group's T0 mean, with the paper's break dates.
- The paper's break detection run on the comparison series. Breaks at the same dates would weaken attribution.

**Export.** Only the figure and the aggregate tables leave the SRE, as images. All post-level data stays inside.

## Open decisions and risks

- **News outlets.** Dropped. The response letter's promise of "about 5 news outlets" must be removed or rephrased as future work.
- **Collection country.** Brazil this week, for the manuscript; Italy later, for the Italian paper. Italy's selection is ready (187 Pages, about 398,600 rows). The default weekly budget fits one country at 400,000 rows, so collecting both within a week needs the raise requested in PPX-2139.
- **Notability.** The frame holds Pages with a Wikipedia article and a Wikidata username: celebrities, clubs, brands and institutions, not small creators. The comparison is "large non-political Pages", which matches the paper's prominent politicians better than the long tail would. Say so.
- **Survivorship.** The frame needs a Page that MCL still serves in 2026, under a username Wikidata still records. Pages that died or were renamed since 2021 are missing (the 129 and 169 unmatched URLs include some). This favours Pages that stayed viable, which inflates the contrast. The politicians' Pages face the same condition only partly. Report the unmatched counts, the step 4 skips (24 for Italy) and the step 7 filter, and the results without the filter.
- **Classification by rule.** Families come from regular expressions on Wikidata class labels, and there is no hand screen. The audit measures how often a political Page gets through, and robustness (vi) and (vii) check the content side. If either coder flags more than 10% of the audit, tighten the rules and rerun steps 3–5 (free) before collecting.
- **Brazil was a 2021 test country.** Meta reduced political content for a small share of users in Brazil from February 2021 (Meta newsroom, 10 February 2021; check the citation). "Pre-policy" T0 overlaps that test, which works against finding a T1 drop.
- **The 2022 election** falls in T1 and is specific to politicians. Inference rests on T2 vs. T0.
- **Self-declared categories.** MCL categories are set by Page admins; they only veto (drop or exclude), never admit on their own.
- **The monthly wipe.** All downloads must finish in December. `LIST_ID`, `RANK_USERNAMES`, `RANK_FAMILY`, `FINAL_IDS` and the job IDs are echoed into notebook cells.
- **Activity rule.** `collect_v2.R` uses "posts in every phase". Replace it with the paper's exact rule if that differs (this repository holds the Italian pipeline).

## Sources

- Wikidata Query Service and the Wikimedia per-article pageviews API (2020, user agents), queried 14 December 2026 by `frame_wikidata.R`.

Meta for Developers, fetched 14 December 2026. Meta now serves these at `developers.facebook.com/documentation/meta-content-library/…`; the old `/docs/content-library-and-api/…` URLs redirect.

- Guide to Facebook posts data (updated 1 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/fb-posts>
- Guide to Facebook Pages data (updated 16 Nov 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/fb-pages>
- Data dictionary (updated 1 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/appendix/data-dictionary>
- Rate limiting and query budgeting (updated 1 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/rate-limiting>
- Search guide (updated 9 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/search-guide>
- Changelog (updated 16 Nov 2026; newest entry 9 Nov 2026): <https://developers.facebook.com/documentation/meta-content-library/changelog>
- The `mcl-api` skill v2.5.1 (ID handling, date-boundary observations, snapshot cap, the monthly wipe); the manuscript, Section 3.2.
