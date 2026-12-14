# Non-political comparison Pages for R3.9: procedure, version 2

14 December 2026, revised the same day after the SRE smoke test. Changes from v1 are listed in `review.md`, including the addendum on the revision. Scripts:
- `frame_wikidata.R` (step 0) runs outside the SRE on public data.
- `comparison_pages_v2.R` (steps 1–5) spends no budget.
- `collect_v2.R` (steps 6–7) spends budget.

## Summary

The plan works in the Meta Content Library (MCL), API v6.0. We take Brazilian Facebook Pages that were popular before the policy, measured outside Facebook, and keep those whose categories are all clearly non-political. We screen them by hand and collect their posts over the paper's 260 weeks (3 January 2021 to 27 December 2025, UTC). The paper's analysis is then repeated on them, with one question: **did politicians lose more reach than comparable non-political Pages, relative to each group's own T0?**

Five design choices matter most:

- **The frame is built outside MCL, because MCL cannot list Pages without a keyword.** A posts search needs one of `q`, `link`, `post_ids` or `surface_ids`. A Pages search needs `q` or `page_ids`, even with country and category filters. Both fail with subcode 3790086, and the UI refuses a keyword-free search too [verified 2026-12-14]. The v1 frame, the most-viewed posts on random T0 days, is therefore not reachable. Instead:
  - We use Wikidata items tied to the country that have a Facebook username (P2013).
  - Political, news, dead and dissolved items are removed.
  - The rest are ranked by their 2020 Wikipedia pageviews, on it.wikipedia and pt.wikipedia.
  - The top 1,000 per country were imported as producer lists in the Content Library UI. MCL matched 831 for Brazil and 871 for Italy.
- **Select on popularity before T0, measured off Facebook.** 2020 pageviews are independent of Facebook's distribution, so selection does not use the outcome. The T0 baseline needs no split sample. Pages popular in 2020 can still lose attention later, which works *against* the paper.
- **A stated estimand.** The estimand is the difference between groups in the account-level log change from T0 (see "Analysis plan"). It differences out shocks that hit all Pages.
- **Budget decides n.** We target 20 to 30 Pages, filled family by family in pageview order, up to min(400,000 rows, 80% of headroom).
- **News is dropped from this revision.** Meta also cut news distribution, so news is a second treated group, not a control. Five large outlets would also cost about the whole weekly budget. The response letter must change accordingly.

Collection is in Brazil, as in v1; the Italian list is ready if the authors prefer Italy (see "Open decisions"). Brazil steps 1–5 run on Tuesday, collection on Wednesday, and the go/no-go stays on Friday 18 December.

## What MCL allows

Facts were checked against Meta's docs on 14 December 2026 (sources at the end) and, where marked **Verified**, measured in the SRE the same day. The smoke test used Italy, no jobs were submitted, and `total_usage` was unchanged throughout.

| Fact | Status | Detail |
| --- | --- | --- |
| A posts search with only `surface_types`, `surface_countries`, `lang`, `since`, `until` runs | **Verified: no** | Fails with 3790086, "Input at least one parameter [q, link, post_ids, surface_ids]". The same happens without `lang`, with `lang` as a list, and with the country alone. `q` alone runs |
| A Pages search with `categories` + `admin_countries` and no `q` | **Verified: no** | 3790086, requiring `q` or `page_ids`. With `q` added, it runs |
| The UI runs a keyword-free search (for an API search ID) | **Verified: no** | The UI requires a keyword |
| Producer lists: CSV import of `Producer URL`, ≤ 1,000 rows; an API list ID per list | **Verified** | BR `2026-12-14-ghue` (831 matched of 1,000), IT `2026-12-14-fqfl` (871 of 1,000). An ID is a snapshot: editing the list needs a new ID |
| Previews and estimates cost no budget | **Verified** | `total_usage` unchanged across previews, Page lookups and an estimate. The cap read from `budgets` was 500,000 |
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
   - **Output:** the top 1,000 eligible per country, imported in the Content Library UI as a producer list, with an API list ID generated for each. `rank_{IT,BR}.R` prints the ranking as R code for a notebook cell.

   | | Italy | Brazil |
   | --- | --- | --- |
   | Wikidata items with a Facebook username | 9,125 | 7,030 |
   | with 2020 pageviews | 4,162 | 4,013 |
   | eligible | 3,069 | 2,909 |
   | imported | 1,000 | 1,000 |
   | matched by MCL | 871 | 831 |

   The URLs MCL did not match are in `data/frame/not_found_{IT,BR}.csv`; most are renamed or deleted Pages.
1. **Read the list.** `lists/producers/{LIST_ID}`. Only Pages are kept; profiles are counted.
2. **Page metadata.** `facebook/pages/preview` with `page_ids` in batches of 100, including `page_transparency{has_run_political_ads}`. Pages that are not returned are counted, not silently lost.
3. **Rank and classify.**
   - **Rank:** Pages are matched to the ranking by username, ignoring case. Unmatched Pages (old-style or numeric URLs) are ranked last and counted.
   - **Drop** if any category is on the drop list or matches the drop pattern.
   - **Keep** if every category is on the keep list and the Page has not run political or issue ads.
   - **Screen** everything else.
4. **Hand screen** inside the SRE, for the 150 highest-ranked keep and screen Pages.
   - The material is the five most-viewed T0 posts per Page, from a `surface_ids` search, which needs no keyword.
   - Two coders read name, About, categories and posts. Each codes keep or drop and assigns one of six families.
   - Report agreement and Cohen's kappa.
5. **Size and select.**
   - Estimates per Page × year (UNIX seconds), and per phase as a pre-screen. A Page estimated at 0 in a phase is held back and counted as a survivorship loss.
   - Read the headroom from `budgets`.
   - Fill the families round-robin, highest 2020 pageviews first, up to min(400,000, 0.8 × headroom).
   - Print `FINAL_IDS` as code.
6. **Collect** with `collect_v2.R`:
   - a free positive control with the paper's exact `fields` string, which stops unless `statistics.views`, `surface.id` and `creation_time` come back;
   - Page × year chunks, split into quarters above 90,000;
   - a budget check;
   - SNAPSHOT jobs at 1 a minute, each written to a ledger before anything else, with a second guard on query names;
   - slots freed by deleting our own jobs once downloaded, only when 90 are active;
   - downloads in the same calendar month, with the required fields asserted again on the first file;
   - the window clipped and duplicates removed.
7. **Weekly series as in the paper.** UTC date and Sunday weeks, the same imputation functions (group "Comparison"), and the paper's activity filter applied to the collected posts.

## Category rules

All of a Page's categories must be on the keep list. Labels come back in English as plain strings [verified 2026-12-14]; check `category_values.csv` from step 3 by eye before coding. The drop pattern also catches Portuguese and Italian forms.

| Rule | Families | Example labels |
| --- | --- | --- |
| Keep | Entertainment products | Movie, Fictional Character, Video Game, Gaming Video Creator |
| Keep | Sport | Athlete, Sports Team, Sports League, Amateur Sports Team, Sports |
| Keep | Music and arts | Musician/Band, Musician, Artist, Album, Dancer |
| Keep | Food and drink | Food & Beverage, Kitchen/Cooking, Restaurant, Recipe, Bakery |
| Keep | Brands and retail | Brand, Product/Service, Shopping & Retail, Clothing (Brand), Beauty, Cosmetic & Personal Care, Motor Vehicle Company, App Page |
| Keep | Lifestyle | Pet, Animal, Travel Company, Hotel, Fashion Model, Games/Toys |
| Drop | Politics, government | Politician, Political Party, Political Organization, Political Candidate, Government Official, Government Organization, Public & Government Service |
| Drop | News | News & Media Website, Media/News Company, Newspaper, Magazine, Journalist, News Personality, TV Channel, Radio Station, Broadcasting & Media Production Company |
| Drop | Advocacy, religion | Nonprofit Organization, NGO, Community Organization, Cause, Religious Organization, Church |
| Screen | Broad or risky | Public Figure, Digital Creator, Video Creator, Blogger, Personal Blog, Community, Entertainment Website, Media, Writer, Education, **TV Show, Comedian, Interest** (moved from keep), any Page that has run political or issue ads, any Page with no category |

## Budget and timeline

- **Average per account.** 2,045,805 / 776 = 2,636 posts per account over the window.
- **Per Page.** A Page posting 10 times a day yields 10 × 1,820 = 18,200 rows.
- **Fit.** 20 such Pages is 364,000 rows. 30 fit only if they post about 7 times a day or less, so the target is a row ceiling, not a Page count.
- **Discovery** costs nothing: previews and estimates are free [verified 2026-12-14].

| Day | Work | Budget |
| --- | --- | --- |
| Mon 14 Dec | Done: smoke test (Italy), step 0 for both countries, producer lists and API list IDs | None |
| Tue 15 Dec | Brazil steps 1–3 (minutes), step 4 (two coders, 150 Pages), step 5; `FINAL_IDS` pasted into a notebook cell. Measure σ (account-level log change) on the politicians | Previews and estimates |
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
- (vi) the share of comparison posts matching a Portuguese political-term dictionary, as an aggregate.

**Descriptive.**
- An event-study figure: weekly log mean views per group, normalised to the group's T0 mean, with the paper's break dates.
- The paper's break detection run on the comparison series. Breaks at the same dates would weaken attribution.

**Export.** Only the figure and the aggregate tables leave the SRE, as images. All post-level data stays inside.

## Open decisions and risks

- **News outlets.** Dropped. The response letter's promise of "about 5 news outlets" must be removed or rephrased as future work.
- **Collection country.** Brazil, as in v1. The Italian list (`2026-12-14-fqfl`, 871 Pages) is ready. The budget allows one country at 20–30 Pages this week, so collecting Italy instead, or both at a smaller n, is the authors' call before Wednesday.
- **Notability.** The frame holds Pages with a Wikipedia article and a Wikidata username: celebrities, clubs, brands and institutions, not small creators. The comparison is "large non-political Pages", which matches the paper's prominent politicians better than the long tail would. Say so.
- **Survivorship.** The frame needs a Page that MCL still serves in 2026, under a username Wikidata still records. Pages that died or were renamed since 2021 are missing (the 129 and 169 unmatched URLs include some). This favours Pages that stayed viable, which inflates the contrast. The politicians' Pages face the same condition only partly. Report the unmatched counts, the step 5 pre-screen and the step 7 filter, and the results without the filter.
- **Classification by regex.** The Wikidata flags are regular expressions on class labels. The category rules and the hand screen are the real filter; the flags only cut the list to 1,000.
- **Brazil was a 2021 test country.** Meta reduced political content for a small share of users in Brazil from February 2021 (Meta newsroom, 10 February 2021; check the citation). "Pre-policy" T0 overlaps that test, which works against finding a T1 drop.
- **The 2022 election** falls in T1 and is specific to politicians. Inference rests on T2 vs. T0.
- **Self-declared categories.** The hand screen is required, and its kappa is reported.
- **The monthly wipe.** All downloads must finish in December. `LIST_ID`, `RANK_USERNAMES`, `FINAL_IDS` and the job IDs are echoed into notebook cells.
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
