# Non-political comparison Pages for R3.9: procedure, version 2

14 December 2026. Changes from v1 are listed in `review.md`. Scripts: `comparison_pages_v2.R` (steps 0–7, no budget spent except possibly by previews and estimates; step 0 measures that) and `collect_v2.R` (step 8, spends budget).

## Summary

The plan works in the Meta Content Library (MCL), API v6.0. We find Brazilian Facebook Pages that were popular before the policy and whose categories are all clearly non-political, screen them by hand, and collect their posts over the paper's 260 weeks (3 January 2021 to 27 December 2025, UTC). The paper's analysis is then repeated on them, with one question: **did politicians lose more reach than comparable non-political Pages, relative to each group's own T0?**

Five design choices matter most:

- **Select on the pre-policy period.** Sample days come from 3 January to 21 August 2021, inside T0 and before the T1 detection range. Selection days are left out of the T0 baseline, so selection and estimation do not share the same posts.
- **Two frames, opposite biases.** The primary frame is Pages behind the most-viewed posts on 40 random T0 days. These were popular in 2021, so their later decline is partly regression to the mean, which works *against* the paper. The cross-check frame is the Page search by category and admin country, sorted by 2026 followers. It is biased toward survivors, which works *for* the paper. We report the overlap; a result that holds for the primary frame is conservative.
- **A stated estimand.** The estimand is the difference between groups in the account-level log change from T0 (see "Analysis plan"). It differences out shocks that hit all Pages.
- **Budget decides n.** We target 20 to 30 Pages, filled family by family, up to min(400,000 rows, 80% of headroom).
- **News is dropped from this revision.** Meta also cut news distribution, so news is a second treated group, not a control, and five large outlets would cost about the whole weekly budget. The response letter must change accordingly.

Italy is used only on Monday, for the smoke test and to fix the category lists. Brazil discovery runs Monday and Tuesday, collection on Wednesday, and the go/no-go stays on Friday 18 December.

## What MCL allows

Checked against Meta's docs on 14 December 2026 (sources at the end). **Confirmed** means a doc page says so. **Corrected** means v1 said otherwise. **Open** means it can be settled only inside the SRE; each open item is in the step 0 smoke test.

| Fact | Status | Detail |
| --- | --- | --- |
| `q` is optional on `facebook/posts/preview` | Confirmed | Posts guide: "Q Optional". It documents q-less search only with `surface_ids` |
| A search with only `surface_types`, `surface_countries`, `lang`, `since`, `until` runs | **Open** | No example in the docs. Smoke test 0a; if it fails, the category frame becomes the primary frame |
| `surface_types` and `surface_countries` are lists; `lang` is a string or array | Confirmed | Countries are ISO alpha-2, upper case. `lang` is ISO 639-1, "in a single string … or in an array" |
| `surface_countries` = the admin's country | Corrected (refined) | It filters on "the country location from the transparency section". The data dictionary defines that as "the predicted primary country locations of people who manage this Facebook Page": predicted, and possibly several countries |
| `since`/`until` accept UNIX seconds, are UTC, and are inclusive | Confirmed | "created on or after / on or before"; "based on UTC". The skill observed that a *date-form* `until` covers only about the first hour of that day, so v2 sends UNIX seconds and still filters `creation_time` |
| Default sort `most_to_least_views`; sort only in sync searches | Confirmed | Posts guide |
| At most 1,000 results per sync search | Confirmed | Posts guide and search guide |
| `limit` ≤ 100 per page | Not re-found today | Skill (changelog 2025-07-15). The docs' examples page by 10 |
| Fields `surface{id,name,type}`, `statistics{views,reaction_count,comment_count,share_count}`, `creation_time`, `lang` | Confirmed | Data dictionary |
| `views` withheld below 100 | Confirmed, nuanced | "Only posts with more than 100 views display the view count." Counts are refreshed every 5–7 days for posts older than 180 days; they are lifetime counts at the last refresh |
| `page_categories` | Confirmed: "list of up to three categories … selected by the Page manager" | Element shape (string or object) is **open**: smoke test 0c; `cat_labels()` handles both |
| `categories` filter on `facebook/pages/preview` (a list); `admin_countries` (a list, ISO alpha-2) | Confirmed | Value format is **open**: the guide only links Facebook's Help page on categories. Smoke test 0d tries the label as returned, then UPPER_SNAKE |
| Page sort | Corrected | `most_to_least_follower_count` (default; "may be reduced data quality") or `newest_to_oldest` |
| `page_ids` ≤ 250, `post_ids` ≤ 250 | Confirmed | Pages and posts guides |
| `page_transparency.has_run_political_ads` | Confirmed (new to the plan) | Data dictionary. Whether field expansion serves it is **open**: smoke test 0c |
| `estimate` costs no budget | **Open** | The docs are silent; the skill says free. Smoke test 0e reads `budgets` before and after |
| Previews cost no budget | **Open** | The rate-limiting page counts "data records" retrieved through the Library and API combined and does not exempt previews. Smoke test 0b measures it. Worst case 2 × 40,000 rows, which still fits |
| 60 sync calls/min; 1 async query/min; 500,000 rows per rolling 7 days, shared by UI and API; raised on request | Confirmed | Rate-limiting page; read `max_usage_limit` from `budgets` |
| 100,000 rows per async query | Confirmed | Search guide |
| 100 concurrent SNAPSHOT jobs; no job survives the monthly wipe | From the skill (verified 2026-09-02) | Not on the pages read today. `collect_v2.R` enforces both |
| Latest changelog entry | Checked | 9 November 2026: v5.0 deprecated. v6.0 is current; nothing since affects this plan |

## Procedure

Steps 0 to 7 run in `comparison_pages_v2.R` and cache to disk, so a rerun repeats nothing. Step 8 is `collect_v2.R`.

0. **Smoke test** (both countries, minutes). It checks:
   - (a) a q-less country/day search returns `surface.id`, `statistics.views` and `creation_time`, inside the requested UTC window;
   - (b) the budget cost of a preview;
   - (c) the shape of `page_categories`, and whether `page_transparency{has_run_political_ads}` is served;
   - (d) the value format of the `categories` filter;
   - (e) the budget cost of an estimate.

   Results go in `smoke.rds` and are copied into the notebook.
1. **Draw sample days.** 40 days, 5 per month, 3 January to 21 August 2021, seed 20211, the same for both countries. The list is printed as R code for a notebook cell.
2. **Top-viewed posts per day.** Up to 10 pages of 100, using `surface_types = page`, `surface_countries`, `lang`, and a UTC day in UNIX seconds. Posts are kept only if `creation_time` falls on that UTC day.
3. **Candidate pool.** Pages on at least 3 of the 40 days, with median views, best rank and video share recorded.
4. **Page metadata.** `facebook/pages/preview` with `page_ids` in batches of 100. Pages that are not returned are counted, not silently lost.
5. **Classify.** Drop if any category is on the drop list or matches the drop pattern. Keep if every category is on the keep list and the Page has not run political or issue ads. Everything else goes to the hand screen.
   - **3b, cross-check.** The `categories` + `admin_countries` search per keep label, 100 Pages each. Only the overlap is reported; these Pages are not collected unless the primary frame falls short of 20.
6. **Hand screen** inside the SRE. Two coders read name, About, categories and the five most-viewed sampled posts (text fetched by `post_ids`). Each codes keep or drop and assigns one of six families. Report agreement and Cohen's kappa.
7. **Size and select.** Estimates per Page × year (UNIX seconds), and per phase as a pre-screen: a Page estimated at 0 in a phase is held back and counted as a survivorship loss. Read the headroom from `budgets`. Fill the families round-robin, most persistent Pages first, up to min(400,000, 0.8 × headroom). Print `FINAL_IDS` as code.
8. **Collect** with `collect_v2.R`:
   - a free positive control with the paper's exact `fields` string, which stops unless `statistics.views`, `surface.id` and `creation_time` come back;
   - Page × year chunks, split into quarters above 90,000;
   - a budget check;
   - SNAPSHOT jobs at 1 a minute, each written to a ledger before anything else, with a second guard on query names;
   - slots freed by deleting our own jobs once downloaded, only when 90 are active;
   - downloads in the same calendar month, with the required fields asserted again on the first file;
   - the window clipped and duplicates removed.
9. **Weekly series as in the paper.** UTC date and Sunday weeks, the same imputation functions (group "Comparison"), and the paper's activity filter applied to the collected posts.

## Category rules

All of a Page's categories must be on the keep list. Labels are as expected in English; `category_values.csv` from the Italian run fixes the lists before Brazil. The drop pattern also catches Portuguese and Italian forms.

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
- **Discovery.** If previews cost budget, discovery adds at most 80,000 rows (step 0 tells).

| Day | Work | Budget |
| --- | --- | --- |
| Mon 14 Dec | Smoke test for IT and BR. Italy steps 1–5; fix the category lists from `category_values.csv` by eye. Brazil steps 1–4 (about 10 minutes of calls) | Previews only |
| Tue 15 Dec | Brazil steps 5–6 (two coders), step 7; `FINAL_IDS` pasted into a notebook cell. Measure σ (account-level log change) on the politicians | Previews and estimates |
| Wed 16 Dec | `collect_v2.R`: about 125 jobs at 1 a minute (about 2 hours to submit), then downloads the same day | ≤ 400,000 rows |
| Thu 17 Dec | Weekly series, estimand, event-study figure, format split; spare day for failed jobs | None |
| Fri 18 Dec | **Go/no-go.** Go if B1 is estimated with a CI and the figure is drawn; otherwise rebut with timing evidence | None |
| Sat 19 – Mon 21 Dec | Section 4.5, figure, response text, appendix (flow diagram, kappa, overlap of the two frames) | None |

Budget is reserved at submission, deleting a job does not refund it, and the window is rolling. A re-collection is therefore not possible before about 23 December. Step 8's assertions exist for this reason.

## Analysis plan

**Unit.** Each account *i* (716 politicians; *n* comparison Pages) and phase *p* ∈ {T1, T2, T3}. Views are imputed as in the paper. Weeks and phases are the paper's, imposed on both groups. The comparison T0 baseline excludes the 40 selection days.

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
- (v) the share of comparison posts matching a Portuguese political-term dictionary, as an aggregate.

**Descriptive.**
- An event-study figure: weekly log mean views per group, normalised to the group's T0 mean, with the paper's break dates.
- The paper's break detection run on the comparison series. Breaks at the same dates would weaken attribution.

**Export.** Only the figure and the aggregate tables leave the SRE, as images. All post-level data stays inside.

## Open decisions and risks

- **News outlets.** Dropped. The response letter's promise of "about 5 news outlets" must be removed or rephrased as future work.
- **Survivorship.** The activity filter favours Pages that stayed viable. Report the count of Pages removed by the step 7 pre-screen and by the step 9 filter, and the results without the filter.
- **Brazil was a 2021 test country.** Meta reduced political content for a small share of users in Brazil from February 2021 (Meta newsroom, 10 February 2021; check the citation). "Pre-policy" T0 overlaps that test, which works against finding a T1 drop.
- **The 2022 election** falls in T1 and is specific to politicians. Inference rests on T2 vs. T0.
- **Self-declared categories.** The hand screen is required, and its kappa is reported.
- **The monthly wipe.** All downloads must finish in December. `SAMPLE_DAYS`, `FINAL_IDS` and the job IDs are echoed into notebook cells.
- **Activity rule.** `collect_v2.R` uses "posts in every phase". Replace it with the paper's exact rule if that differs (this repository holds the Italian pipeline).

## Sources

Meta for Developers, fetched 14 December 2026. Meta now serves these at `developers.facebook.com/documentation/meta-content-library/…`; the old `/docs/content-library-and-api/…` URLs redirect.

- Guide to Facebook posts data (updated 1 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/fb-posts>
- Guide to Facebook Pages data (updated 16 Nov 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/fb-pages>
- Data dictionary (updated 1 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/appendix/data-dictionary>
- Rate limiting and query budgeting (updated 1 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/rate-limiting>
- Search guide (updated 9 Dec 2026): <https://developers.facebook.com/documentation/meta-content-library/content-library-api/guides/search-guide>
- Changelog (updated 16 Nov 2026; newest entry 9 Nov 2026): <https://developers.facebook.com/documentation/meta-content-library/changelog>
- The `mcl-api` skill v2.5.1 (ID handling, date-boundary observations, snapshot cap, the monthly wipe); the manuscript, Section 3.2.
