# Italian study, version 3: frozen specification

Written 22 December 2026, before any of the new results below were computed. Changes after this date are listed at the end, with the reason.

## What had already been seen

This is not a blind pre-registration. Known before writing:

- the paper's results (SocArXiv v2) and its breakpoints, 19 Sep 2021, 1 Jan 2023, 9 Mar 2025;
- the weekly gap between re-elected MPs and 187 non-political Pages, 2021–2025, own posts: −28% (Feb 2021), −40% (Oct 2021), −23% n.s. (Jul 2022), +2% n.s. (Apr 2023), +14% n.s. (Sep 2024), +119% (Jan 2025) (`plan_v2.md`);
- the Brazilian results (`RESULTS_BR.md`), including the account-level ratio at T2, 0.82 with a CI that includes 1.

New, and not seen: all 2020 data, all data after November 2025, the account-level difference-in-differences, the content test, and the breakpoint sensitivity and reliability results for Italy.

## Data

- **Window:** Sunday 5 January 2020 to Saturday 28 November 2026, 360 complete UTC weeks. The paper's window (3 January 2021 to 29 November 2025, 256 weeks) is always reported alongside.
- **Politicians:** the four groups and the account roster of the December 2025 file (`cleaned_posts_20251226_*`). Not today's producer lists.
- **Comparison:** the 187 Pages selected on 14 December 2026, minus any Page both coders flag as political in the 50-Page audit. If either coder flags more than 10%, the rules are tightened before the analysis.
- **Retrieval:** politicians' posts of 2021–August 2025 were read in December 2025. Everything from 1 September 2025 is read again, and four random weeks of 2021–2025 are re-read to measure drift in view counts. If views of matched posts older than three months moved by more than 5% (median), results are given with and without a correction.
- **Outcome:** views per post, the paper's imputation below 100. Main specification: own posts only, both groups.

## Breakpoints: validity and reliability (`breakpoint_sensitivity.R`)

- Procedure as published (notebook 05): Bai-Perron (`strucchange`, mean shift, at most 3 breaks, BIC) and PELT (`cpt.meanvar`, BIC penalty) on weekly mean views, reactions, shares, comments of re-elected MPs; single-linkage clusters at 30 days; a breakpoint is kept if both algorithms find it; T1 first, T3 first after 1 Sep 2024, T2 the one in between with most detections.
- On the paper's window, h = 0.15 allows Bai-Perron breaks only between 19 Sep 2021 and 2 Mar 2025. T1 is on the first of those dates.
- **Long window: minimum segment fixed at 38 weeks**, the paper's value in weeks (h = 0.106). Admissible breaks: 20 Sep 2020 to 1 Mar 2026. The breakpoints found there are the main phases of the updated paper; the v2 dates move to the appendix.
- Sensitivity: minimum segments of 38, 25, 12 and 6 weeks; PELT default and matched; no cap; every retained breakpoint as a phase.
- Reliability: grid over clustering tolerance, PELT penalty, cap and log scale; 200 split-halves of accounts; block bootstrap of residuals; false positives on simulated series without breaks and with the observed autocorrelation; recovery of known breaks. A date is called *reliable* if it is found within 30 days in at least 80% of split-halves.

## Specific to politics? (`its_meta_dates.R`, `estimand_account.R`)

Same models as Brazil, on the long window. Campaign and event dummies: constitutional referendum and regional vote (Sep 2020), government crisis (13 Jan – 13 Feb 2021), general election 2022, European election 2024, referendums of 8–9 Jun 2025 and 22–23 Mar 2026. Extra step in October 2025, when Meta stopped political ads in the EU.

Meta never named Italy among the first test countries (Canada, Brazil, Indonesia, then the US). **For Italy, February 2021 is a placebo date.** The first plausible date is 13 October 2021, when the tests were extended to about 75 more, unnamed, countries.

## Causal test A: account-level difference-in-differences (`did_account.R`)

- Unit: account × week. Outcome: log mean views per own post. Account and week fixed effects; standard errors clustered by account; every account has equal weight.
- Main contrast: re-elected MPs vs comparison Pages. New MPs, prominent politicians and extremists are replications.
- Periods: baseline (5 Jan 2020 – 9 Oct 2021), policy (10 Oct 2021 – 4 Jan 2025), post-reversal (from 5 Jan 2025). Campaign weeks get their own politician × event terms.
- **H1:** politicians' relative reach in the policy period is lower than in the baseline. **H2:** it is higher after the reversal than in the policy period. Both two-sided, α = .05.
- Event study by quarter; reference 2020.
- Checks: joint test of the 2020–2021 pre-trend; placebo dates in the baseline, including February 2021; each non-political family against the others; permutation of the politician label within the pooled accounts; Rambachan-Roth bounds (relative magnitudes), reporting the breakdown value.

## Causal test B: political vs non-political posts of the same politicians (`classify_political.py`, `content_test.R`)

- Political = laws, elections or social topics (Meta's wording). Posts without usable text are excluded and counted.
- Models used unmodified: the approved multilingual zero-shot classifier, or a logistic regression on frozen multilingual embeddings. Whichever scores better on the development half is used.
- Gold standard: 600 posts, stratified by group, year and predicted score; 150 coded by both coders. Half for development, half for one final test.
- **Go only if** kappa ≥ .70, test F1 ≥ .80 and at least 10% of politicians' own posts are non-political. Otherwise the test is reported as not feasible.
- Model: log views on political × period, with account × month fixed effects, clustered by account. Same periods as test A.
- Prediction: political posts lose more in the policy period, and regain it after the reversal.

## How the results will be read

| Result | Claim |
| --- | --- |
| A: H1 and H2 hold and the checks pass; B agrees | Strong evidence that the policy caused the loss |
| A holds; B null or not feasible | Loss specific to political accounts; the content mechanism is not shown |
| A: interval includes zero, or the pre-trend or placebo tests fail | Attribution not established; the paper says so |

## Limits known in advance

Meta never confirmed Italian dates. Audience interest in politics may have changed at the same time. 2020 includes Covid. Comparison Pages were selected on 2020 pageviews, so their baseline is near a peak, which works against H1. Test B misses any demotion applied to whole accounts.

## Changes after freezing

**22 December 2026, test A, before any account-level result was computed.** Details the text above left open, fixed while writing `did_account.R` on simulated data:

- "Every account has equal weight": rows weighted by 1 / (weeks of the account). Unweighted as a robustness row.
- "Quarter": 13 weeks counted from 10 October 2021, so that the policy period is exactly 13 quarters. The first has 14 weeks, the last 8.
- Event windows: elections as in `its_meta_dates.R`; referendums from 30 days before the vote to a week after (21 Aug – 28 Sep 2020, 9 May – 16 Jun 2025, 20 Feb – 30 Mar 2026); government crisis as above.
- Placebo dates: 14 February 2021 (week of Meta's first tests) and every quarter start in the baseline except 10 January 2021, which the crisis term makes the same test. Holm-corrected.
- "The checks pass": the size rule below, and permutation p < .05 for H1 and H2. Family tests and breakdown values are reported, not part of the rule.
- Rambachan-Roth bounds are computed directly, as a union of normal intervals (valid, but wider than those of the HonestDiD package, which the SRE lacks).

**22 December 2026, rule changed before any account-level result was computed: size instead of significance.**

- **Before:** test A failed if the pre-trend test or any placebo date was significant.
- **Now:** test A fails if the largest placebo step in the baseline (absolute, log scale) is half or more of the smaller of the H1 and H2 effects. In the reading table, "the pre-trend or placebo tests fail" means this. The pre-trend and placebo p-values, and the outcome under the replaced rule, are still reported.
- **Why:** in simulations with 280 politicians and 187 Pages, swings of about 10% shared by all politicians made the old rule fail in 97% of series with a real 35% loss; the size rule passed 93% of them. With no true effect, both passed 3% (about 30 series per case).
- **Already known when deciding:** the weekly gap of 2021–2025 fell 28% in February 2021 and 40% in October 2021, a ratio of 0.64 on the log scale. If the account-level results look like that, Italy fails the new rule too.

**22 December 2026, check added before any account-level result was computed: Italian-language Pages only.** While coding the audit, coder 1 noticed that 4 of the 50 Pages post in English. Their audience may be partly foreign, which makes them a weaker comparison, not a political one.

- Language is not an audit criterion, and these Pages stay in the main comparison: the weekly results with them had already been seen.
- Test A is repeated with Italian-language Pages only: at least half of the Page's own posts with a recognised language, from before 10 October 2021, are Italian (`page_language.R`; posts of 10 words or more; Pages with fewer than 20 such posts are "unknown" and left out of the check).
- The verdict stays on all Pages. If H1, H2 or the size rule holds in one version and not in the other, the paper says so.

**22 December 2026, comparison group final.** Both coders coded all 50 audit Pages as not political: agreement 100%, Cohen's kappa undefined because only one category was used. No Page is dropped; the comparison group is the 187 Pages.

**22 December 2026, rule for posts with missing counts, changed before any account-level result was computed: they are kept in both groups.**

- **First version, same day, withdrawn:** comparison posts without a reaction count were to be removed, as the paper does for politicians. No analysis was run with it.
- **What we found:** the count is missing mostly from the most popular posts. Of 2,114 politicians' posts with more than 10,500 reactions in the December 2025 data, 69% came back without a count in December 2026; up to 5,000 reactions, 0.2%. The number of posts falls sharply at exactly 10,000. The same request can return the count one time and not the next. Meta does not document this (ticket PPX-2158, filed the same day).
- **Why the rule matters:** removing these posts removes the most viewed ones, unevenly over time. In the comparison Pages they are 5% of posts and 30% of views.
- **Now:** a post with a missing reaction, share or comment count is kept in both groups. It is left out of the mean of the missing metric only. The posts the paper removed for this reason are restored from its file from before the cleaning (`join_v3.R`).
- **Accounts added:** the paper's cleaning removed 9 accounts completely (3 re-elected MPs, 3 new MPs, 3 prominent politicians; 12,741 posts, 2021-2025), because Meta never returned a reaction count for them, whatever the size of the post. They are added to the roster, before any account-level result was computed (`collect_it_v3.R`, `join_v3.R`). Estimates of 22 December 2026: 2,900 rows for 2020, 1,100 for September-December 2025; from 2026 they are collected with the others. They are left out of the version under the paper's rule. Collected on 22 December 2026: 2,522 posts of 2020 and 984 of September-December 2025. `RESULTS_IT.md`, section 3, includes them.
- Another 56 accounts outside the roster have only Stories, which have no reaction count by design; they stay out.
- **Reactions** remain biased whatever the rule, because the largest counts are the ones missing. Results on reactions are reported with this caution.
- **Checks:** the weekly comparison and the breakpoint tests are run under both rules, and test A is repeated with the paper's rule in both groups. The verdict stays on the new rule. If H1, H2 or the size rule holds in one version and not in the other, the paper says so.
- **Already known when deciding:** for re-elected MPs, the new rule makes the first fall in views larger (about -57% instead of -51%) and the recovery smaller (about +124% instead of +135%).
- **Seen after the decision, on the weekly own-posts gap of 2021-2025:** the steps of February and October 2021 are -25% and -47% (-29% and -43% under the paper's rule), a ratio of 0.45 on the log scale instead of 0.61. The size rule of test A (limit 0.5) is not changed; it is applied to the account-level estimates on the full window.

**23 December 2026, settings of the weekly and account-level comparisons on the long window (`its_meta_dates.R`, `estimand_account.R`), before any 2026 data were collected.** The windows are in one file, `events_it.R`, which `did_account.R` reads too.

- Dates checked on Meta's page (23 December 2026): all match, and Italy is not named. **Correction:** for 13 October 2021 the page says "more countries around the world"; it does not give the number "about 75" used above. **Decided by the authors (28 December 2026):** the paper uses Meta's wording, "more countries around the world", and gives no number.
- The end of political ads in the EU is dated 6 October 2025, from Meta's own update.
- February 2021 stays in the weekly model as a placebo step. The joint test covers only October 2021, July 2022, April 2023, September 2024 and January 2025.
- Bai-Perron on the weekly gap uses the same 38-week minimum segment.
- Account level: T0 starts in January 2020 and the phases are cut at the long window's breakpoints, with the paper's as an alternative. Extra rows: without campaign and event weeks; T3 ending before 5 October 2025; T0 from January 2021.
- On the paper's window both scripts give the same output as before.

**23 December 2026, test B, before any post was classified or hand-coded.** Details the text above left open, fixed while writing the scripts (`content_data.R`, `gold_tool.R`, `classify_political.py`, `content_test.R`) on made-up posts:

- **Usable text:** at least 5 words once links and mentions are removed. Text inside images and videos is not seen. The excluded share is reported by group and period, since a change over time could bias the test.
- **Candidates:** the zero-shot model with one English and one Italian hypothesis, and a logistic regression on frozen embeddings. Classifier and threshold are chosen by 5-fold cross-validation on the development half.
- **"F1"** is the macro average of the two classes. With mostly political posts, the F1 of the political class alone would be high even for a classifier that calls everything political.
- **Gold standard:** drawn from 700 random posts per group and year, as evenly as possible over group, year and three score bands (below .25, .25 to .75, above .75). Weights undo the selection by score, so every group and year counts the same, in F1 and in the non-political share. That share comes from the hand codes.
- **Coding:** two codes, no "unclear". Coders do not see author, group, date, views or score. Kappa is computed on the 150 common posts before discussion; the posts coded differently are then settled together.
- **One test:** the test half is used once; the script refuses a second run.
- **Fixed effects:** account × month, with October 2021 and January 2025 split at the change date (10 October, 5 January). Without the split, simulations read a fall of all posts of an account as an effect on the political ones.
- **"B agrees":** H1 and H2 hold, and the placebo step of 14 February 2021 is less than half of the smaller effect, as in test A.
- If classifying every post is too slow, a random sample of equal maximum size per account and month is used (`PER_CELL`), starting from re-elected MPs.
