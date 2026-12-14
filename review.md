# Review: non-political comparison Pages for R3.9 (plan v1 and `comparison_pages.R`)

Reviewed 14 December 2026. API facts were checked against Meta's docs, fetched today (labelled table: `plan_v2.md`, "What MCL allows"). The R code ran against an offline mock (`mock/`), not against MCL.

**Verdict.** The design can answer R3.9 by 18 December if it states its estimand and fixes the items below. Two v1 claims are unverified rather than wrong: that previews and estimates cost no budget, and that a search with no `q` runs. Both are now measured in the step 0 smoke test.

## Blocking

**B1. No estimand or test.** The plan says to compare "changes relative to each group's own T0" but names no quantity or test. Without one, a falling comparison series cannot be told apart from a falling political series. *Fix:* the account-level contrast in `plan_v2.md`, "Analysis plan". For each account, take the log ratio of mean views per post in a phase to its T0 mean. The difference between group means is the estimand, with a bootstrap CI that resamples Pages within families. The weekly event-study plot is descriptive only.

**B2. Confounders are not addressed, and that is the point of the group.** Facebook-wide shocks hit both groups and difference out under B1: the overall decline in reach, view-metric changes, and refresh latency (all views are one lifetime metric, read at retrieval). Shocks specific to one group do not:
- **Format mix.** Entertainment Pages are video-heavy, and the Reels push raised video views. That makes the comparison rise and overstates the contrast. *Fix:* estimate B1 within `content_type` (video vs. non-video), and report video share by group and phase.
- **The news cut.** Politicians who share news links absorb Meta's news cut; comparison Pages do not. Say so as a limit.
- **The 2022 election.** It falls inside T1 and is specific to politicians. Keep inference on T2 vs. T0.

**B3. The 100-snapshot cap breaks the v1 collection.** 25 Pages × 5 years = 125 jobs, against a cap of 100 concurrent SNAPSHOT jobs (subcode 3790172). *Fix:* `collect_v2.R` counts active snapshots before each submission. When slots run out, it deletes our own jobs once they are downloaded. Deleting a job refunds no budget and loses no data, which is on disk by then.

**B4. The budget arithmetic is inconsistent.** 30 Pages at 10 posts a day is 30 × 18,200 = 546,000 rows, over the 400,000 target. That is more than "20 to 30 Pages under 400,000" allows. Estimates also run about 20% high, and rows are reserved at submission. *Fix:* step 7 fills families round-robin up to min(400,000, 0.8 × headroom) and stops there.

## Should fix

**S1. Construct validity.** Meta demoted political *content*, classified post by post. The paper defines actors. A Page whose categories are all non-political and that passes two coders posts almost no political content. So the comparison is close to "untreated", and any spillover makes it conservative. Two additions:
- Route Pages with `page_transparency.has_run_political_ads` (in the data dictionary today) to the screen.
- Report the share of comparison posts matching a Portuguese political-term dictionary, as an aggregate computed inside the SRE.

Move "TV Show", "Comedian" and "Interest" from Keep to the hand screen. Add a regex backstop for drop labels the list misses or that come back localised.

**S2. Selection is prone to regression to the mean, against the paper.** Pages chosen for being in the top 1,000 on at least 3 of 40 T0 days start from a high point. Their later decline is partly mechanical, which makes the comparison fall and works against attribution. Note also that T0 "views" are lifetime counts read in 2026, not 2021 popularity. *Fix:*
- Drop the 40 selection days from the T0 baseline (a split sample).
- Show the trend within T0.
- Use the `categories` + `admin_countries` Page search as a cross-check frame. It sorts by 2026 followers, so it is biased toward survivors, the opposite direction. Report the overlap between the two frames.
- If politicians fall more than a comparison from either frame, the bias does not matter.

**S3. Survivorship.** Requiring activity in every phase keeps Pages that stayed viable, so their later reach is biased upward and the contrast is inflated. *Fix:*
- Apply the paper's rule to the collected posts, not to estimates. Estimates are coarse at small counts: single-Page estimates of 10 returned 2 rows.
- Report how many Pages each rule removes.
- Report B1 with and without the filter.
- Confirm that the rule in `collect_v2.R` ("posts in every phase") is exactly the paper's. This repo holds the Italian pipeline only.

**S4. Comparability.**
- Restrict politicians to Pages (`surface.type == "page"`) as a robustness check, since the comparison has no profiles.
- Report T0 size (median views, followers) for both groups.
- The paper's 78% is post-weighted and pooled. Compute the politicians' account-level figure too, so B1 compares like with like.

**S5. Retrieval age differs.** The comparison is collected in December 2026; the politicians' posts were collected earlier. Views on late-T3 posts may be less mature in the political data. *Fix:* record both collection dates. Censor T3 weeks that were younger than about 8 weeks at the earlier collection, or keep T2 as the headline.

**S6. News outlets.** News is not a control: Meta also demoted news. Five outlets at 50 posts a day cost 5 × 50 × 1,820 = 455,000 rows, the whole budget. *Recommendation:* drop news from this revision, and change the response letter, which currently promises news outlets.

**S7. Power.** Simulated in R: 716 politicians, a T0→T2 log change of log(0.22) = −1.51, account-level SD σ, and six families with a family effect (SD 0, 0.4).

| Comparison change | σ | n=15 | n=20 | n=25 | n=30 |
|---|---|---|---|---|---|
| no drop | 1.6 | 0.90 | 0.96 | 0.98 | 0.99 |
| −25% | 1.6 | 0.75 | 0.87 | 0.92 | 0.96 |
| −50% | 1.2 | 0.64 | 0.76 | 0.84 | 0.89 |
| −50% | 1.6 | 0.43 | 0.57 | 0.65 | 0.72 |

20 to 30 Pages easily tell a 78% drop from no drop. Telling it from a 50% drop is marginal. Measure σ on the politicians in the SRE before fixing n. The 95% CI half-width at n = 25 is 0.32–0.64 log points.

## Code (v1 → v2)

| # | Issue in v1 | Evidence | Fix in v2 |
|---|---|---|---|
| C1 | `mcl_fromJSON` skips `mcl_quote_ids()` | Mock: 1,242 of 80,000 ID values malformed; one Page became `"1e+15"` and then failed the lookup without a message | Full skill helper |
| C2 | Lookup losses are silent | Mock: 2 of 76 candidates vanished | Reported and counted |
| C3 | `page_categories` as objects crashes `count()` | Mock: "must not contain list or matrix columns" | `cat_labels()` handles strings, objects, empty, absent |
| C4 | Step 7 sends `until` as `"YYYY-MM-DD"` | Skill (verified 2026-08-24): a date-form `until` covers only the first ~25–60 minutes of that day | UNIX seconds, UTC |
| C5 | Day bounds in local time | Docs: `since`/`until` are UTC; the paper's weeks are UTC; Italy changed to DST on 28 Mar 2021 | UTC days, plus a client-side `creation_time` filter |
| C6 | No retry and no page cap in paging | One failed call kills `map_dfr` | Backoff retry, 10-page cap, repeated-cursor guard |
| C7 | Estimate > 0 used as the activity filter | Coarse estimates | Pre-screen only; the real filter runs on posts |
| C8 | Final IDs and days live only on disk | Files are wiped on the 1st | Printed as R code to paste into a notebook cell |
| C10 | Async submission | v1 has none (correct) | Discovery still has no `client$post`; `collect_v2.R` guards with a ledger and a query-name check, and waits 61 s between jobs |

v2 has these checks on the mock (`Rscript mock/run_mock.R strings|objects`), and all pass:
- No POST call during discovery.
- IDs are intact.
- A rerun makes no new calls.
- A rerun of collection submits nothing.
- A missing `statistics.views` stops collection before the first job.

## Nice to have

- **N1.** Meta began testing reduced political content in Brazil in February 2021 (Meta newsroom, 10 Feb 2021; check the citation). "Pre-policy" T0 therefore overlaps a small test. Say so.
- **N2.** Run the paper's break detection on the comparison series. A break at the same dates would weaken attribution.
- **N3.** Italy: keep the pilot to the smoke test and fixing the category lists on Monday, as v1 already proposes. Do not hand-screen Italian Pages.
- **N4.** The views threshold: the dictionary withholds counts with "fewer than 100" views, while the paper imputes "100 or fewer". Exactly 100 is ambiguous; harmless, but say "withheld below about 100".
- **N5.** Meta's docs moved to `…/documentation/meta-content-library/`: update the paper's links.

## Addendum: after the SRE smoke test (14 December 2026)

The smoke test ran in the SRE on Italy, with no jobs and no budget spent. It settled both open claims:

- **Previews and estimates are free.** `total_usage` did not change.
- **A search with no `q` does not run.** `facebook/posts/preview` needs one of `q`, `link`, `post_ids` or `surface_ids`. `facebook/pages/preview` needs `q` or `page_ids`, even with `categories` and `admin_countries`. Both fail with 3790086. The UI also refuses a keyword-free search, so an API search ID cannot carry one.

So v1's frame (top posts on 40 random days) and v2's cross-check frame (category search) are both out of reach. v2 now builds the frame outside MCL and brings it in as a producer list. The rest of `plan_v2.md` was revised to match. What this changes in the review:

- **S2 (regression to the mean).** Mostly resolved.
  - Selection is now on 2020 Wikipedia pageviews, which are not Facebook's outcome, so the split-sample exclusion of the 40 selection days is gone.
  - Robustness (v) drops the Pages with the highest 2020 pageviews.
  - The two-frame overlap is no longer reported.
- **S3 (survivorship).** Sharper, not weaker.
  - The frame requires a Page that MCL still serves in 2026, under a username Wikidata still records.
  - 129 of 1,000 Italian and 169 of 1,000 Brazilian URLs did not match.
  - The fixes already listed stand, and the unmatched counts go in the flow diagram.
- **New, notability.** The frame is large, notable Pages. That is closer to prominent politicians than to the long tail; state it as the comparison's scope.
- **S1.**
  - `page_transparency.has_run_political_ads` is served, so routing those Pages to the screen works as planned.
  - The `categories` filter takes the label as returned; UPPER_SNAKE fails with 3790009.
- **C2 and C3.** `page_categories` comes back as plain strings; `cat_labels()` still handles objects. The mock now:
  - imitates the keyword rule and `lists/producers/{id}`;
  - checks that profiles are excluded and that the username ranking ignores case and puts unmatched Pages last.

  All checks pass for both category shapes.
- **Timeline.** Unchanged. Monday's work is done: the smoke test, the frame, the lists and the API list IDs.
