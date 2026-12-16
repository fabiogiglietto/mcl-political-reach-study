# Comparison Pages for Brazil: results (R3.9)

15 December 2026. These are results for the Brazilian manuscript (Media and Communication 13549, reviewer request R3.9: a non-political comparison group). Only aggregates appear here: coefficients, p-values, dates and counts. Bruna ran the analysis in her SRE with `r39_analysis_BR.ipynb` (shared folder `~/shared/brpol/r39_comparison/`), and the same notebook reproduces every number below. How the Pages were selected and collected: `HANDOFF_BR.md` and `plan_v2.md`.

## In one paragraph

Compared with 66 large non-political Facebook Pages, Brazil's re-elected legislators lost about a third of their reach per post at each of two points in 2021, lost about a quarter more in spring 2023, and more than recovered after Meta's 2025 reversal. The comparison Pages show no rebound at the reversal. The same pattern appears whether the breaks are Meta's announced dates or the manuscript's data-driven breakpoints. Because changes that affected all of Facebook cancel out in the comparison, these losses are specific to political accounts.

## What was compared

| | |
| --- | --- |
| Politicians | The manuscript's discovery group, `MPs_Active2021_Reelected2022`, weekly series from the manuscript's pipeline (`weekly_aggregation_20260314_150722.rds`) |
| Comparison | 66 non-political Pages: brand, entertainment, music, sport (14 each) and culture (10). Drawn from Brazilian Wikidata items with a Facebook username, ranked by 2020 Portuguese Wikipedia pageviews (popularity measured before the policy and outside Facebook). Kept only where the Wikidata family and the Page's MCL categories agree (7,030 items → 1,000 imported → 831 matched by MCL → 611 kept → 66 selected within the query budget) |
| Posts | 314,306 comparison posts, 260 Sunday weeks, 3 January 2021 to 21 December 2025 (UTC); views withheld below 100 imputed as in the manuscript |
| Audit | Two coders (Bruna and Giada), blind, 50 random Pages, each with its five most-viewed pre-policy posts. **0 of 49 Pages flagged political by either coder** (agreement 100%; kappa undefined because no Page was flagged; the share of political Pages is at most about 6% with 95% confidence). No Page was removed |

## Method

The outcome is log weekly mean views per post. For each group, and for the **gap**, log(politicians) − log(comparison), the weekly series is regressed on a step at each date plus dummies for the 2022 general and 2024 municipal campaigns, with Newey-West standard errors (lag 4). A step in the gap is a change in politicians' reach **relative to** non-political Pages. Facebook-wide changes (ranking updates, the Reels push, the general decline in reach) affect both groups and cancel. Steps are reported as % changes.

The main specification uses **own posts only**: reshares are excluded in both groups, since they carry almost no views and their share differs between groups (politicians 0.1–2% of posts per year, comparison Pages 5–8%).

Two sets of dates are tested:
1. **Meta's announced dates**, fixed in advance (confirmatory): initial tests, Brazil named (10 Feb 2021); expansion to more countries (13 Oct 2021); global implementation (19 Jul 2022); engagement de-emphasis (20 Apr 2023); user controls (4 Sep 2024); reversal (7 Jan 2025).
2. **The manuscript's breakpoints** T1 = 26 Sep 2021, T2 = 30 Apr 2023, T3 = 9 Mar 2025 (sensitivity). They were detected in the politicians' own series, so a step there is not a confirmatory test.

Exploratory Bai-Perron (h = 0.15, at most 5 breaks, LWZ) is run on the gap.

## Results

### 1. At Meta's dates, own posts only (main result)

| Meta's date | Politicians | Comparison Pages | **Gap** |
| --- | --- | --- | --- |
| Initial tests (Feb 2021) | −50%*** | −21%*** | **−37%***** |
| Expansion to more countries (Oct 2021) | −53%*** | −31%*** | **−32%***** |
| Global implementation (Jul 2022) | +1% | +12% | −10% (p = .34) |
| Engagement de-emphasis (Apr 2023) | −48%*** | −30%** | **−25%** (p = .001) |
| User controls (Sep 2024) | +7% | −11% | +21% (p = .053) |
| Reversal (Jan 2025) | +121%*** | −13% | **+153%***** |

Joint Wald test of the six steps in the gap: p ≈ 10⁻¹⁵². *** p < .001, ** p < .01.

With all posts (reshares included) the gap is nearly identical: −30%, −32%, −17% (p = .10), −24% (p = .002), +24% (p = .03), +148%.

### 2. At the manuscript's breakpoints (sensitivity)

| Breakpoint | Politicians | Comparison Pages | **Gap** |
| --- | --- | --- | --- |
| T1, 26 Sep 2021 | −57% | −31% | **−37%** |
| T2, 30 Apr 2023 | −47% | −26% | **−29%** |
| T3, 9 Mar 2025 | +162% | −28% | **+262%** |

Own posts, all p < .001. All posts: gap −39%, −31%, +257%.

### 3. Which dates fit best, and where the data put the breaks

- **Fit (BIC, lower is better), gap series:** manuscript's breakpoints −519.5, Meta's dates −453.4. For the politicians' own series: data-driven breaks −537.5, manuscript's breakpoints −526.1, Meta's dates −498.5. Changes in reach line up better with when the data show them than with Meta's announcements: rollout lagged the announcements, or was gradual.
- **Bai-Perron on the own-posts gap** (95% intervals): 14 Nov 2021 [26 Sep – 12 Dec 2021], 28 May 2023 [2 Apr – 30 Jul 2023], 9 Jun 2024 [21 Apr – 11 Aug 2024], 16 Mar 2025 [9 – 30 Mar 2025]. The intervals cover Meta's October 2021 expansion and April 2023 engagement de-emphasis. Three of the four breaks sit close to the manuscript's T1–T3.

### 4. The politicians' series alone (as in the manuscript)

Steps in views at Meta's dates: −50%, −53%, +1%, −48%, +7%, +117%. Reactions, shares and comments move the same way: the reversal is +294% to +333% for them.

### 5. Account-level estimand (planned headline, `plan_v2.md`)

Run by Bruna on 16 December 2026 with `r39_estimand_BR.ipynb` (`estimand_account.R`). For each account: the log change in mean views per post from T0 to each phase (the manuscript's T1–T3). **pol / comp** = the group's mean change (exp of the mean log change); **ratio** = exp(Δ), politicians relative to comparison Pages. A ratio below 1 means politicians lost more. 95% bootstrap CIs, 10,000 draws, resampling comparison Pages within families (**CI family**) or individually (**CI page**). *p* is a Welch test on the log changes.

Politicians: `MPs_Active2021_Reelected2022`, 357 accounts, 1,099,091 posts. Comparison: 66 Pages, 314,306 posts; families known for all 66; 18 have run political or social-issue ads. Accounts active in all four phases (the paper's filter): 324 politicians, 65 comparison Pages. At T0 (own posts) the median comparison Page had 320,658 mean views per post over 173.5 posts; the median politician had 6,944 over 403.

**Main specification, own posts:**

| Phase | n pol | n comp | Politicians | Comparison | **Ratio** | CI family | CI page | *p* |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| T1 | 324 | 61 | −18% | −24% | 1.08 | [0.83, 1.44] | [0.88, 1.32] | .47 |
| **T2 (headline)** | 324 | 62 | −63% | −55% | **0.82** | **[0.63, 1.10]** | [0.65, 1.06] | .13 |
| T3 | 323 | 58 | +5% | −70% | 3.57 | [2.65, 4.98] | [2.69, 4.80] | 8 × 10⁻¹³ |

**Robustness** (each a full re-estimate; ratio and family CI):

| Variant | T1 | T2 | T3 |
| --- | --- | --- | --- |
| All posts | 1.10 [0.81, 1.67] | 0.86 [0.59, 1.46] | 5.42 [2.82, 11.78] |
| (i) Own, video only | 1.55 [0.96, 2.70] | 0.72 [0.48, 1.20] | 3.37 [2.25, 5.56] |
| (i) Own, non-video | 1.06 [0.87, 1.32] | **0.76 [0.61, 0.96]** | 3.19 [2.38, 4.53] |
| (ii) Political Pages only | 1.07 [0.82, 1.44] | 0.82 [0.63, 1.09] | 3.56 [2.65, 5.01] |
| (iii) No activity filter | 1.08 [0.84, 1.45] | 0.84 [0.64, 1.12] | 3.55 [2.65, 4.98] |
| (iv) Median views | 0.91 [0.72, 1.20] | **0.69 [0.53, 0.94]** | 2.18 [1.61, 3.09] |
| (v) Without top 10% by pageviews | 1.13 [0.92, 1.47] | 0.83 [0.61, 1.11] | 3.47 [2.55, 4.94] |
| (vii) Without political-ads Pages | 0.99 [0.70, 1.41] | 0.80 [0.61, 1.12] | 3.34 [2.55, 4.56] |

(vi) needs post text and was not run. Group changes for the variants are in the notebook output.

**Reading.** At T2 politicians' views per post fell more than comparison Pages' (−63% against −55%), but the main CI includes 1 (no difference). It excludes 1 only with median views (0.69) and non-video posts (0.76). At T1 there is no difference. At T3 the ratio is large because comparison Pages fell 70% while politicians held level, not because politicians recovered relative to their own T0. T3 also carries the retrieval-age caveat (review S5). Compared with the weekly gap in sections 1–2 (−29% at T2, p < .001), the account-level result is weaker and not significant for the typical account.

## How to read it, and what to be careful about

- **The declines in 2021 and 2023 and the 2025 recovery are specific to politics.** Non-political Pages also lost reach at most of these dates, but much less. The manuscript's raw declines therefore overstate the policy effect. The gap is the part attributable to treating political content differently.
- **The July 2022 "global implementation" left no politics-specific step** in Brazil, which fits Brazil being an early test country.
- **The T3 gap (+262%) is partly a comparison decline.** At the manuscript's T3 (March 2025) the comparison Pages fell 28%, while at Meta's reversal date (January 2025) they barely moved (−13%, n.s.). Report the politicians' own rebound (+162%) alongside the gap, and do not read the whole gap as recovery.
- **The February 2021 step rests on about six weeks of data before it.** Brazil was one of the first test countries, so part of the policy may already be in the baseline. That would work against finding a decline.
- **The comparison group is notable Pages** (celebrities, clubs, brands): Pages with a Wikipedia article and a username Wikidata still records. Pages that died or changed name since 2021 are missing (169 of 1,000 URLs were not matched by MCL), which favours Pages that stayed viable.
- **News outlets are not in the comparison**, because Meta also cut news distribution: news is a second treated group, not a control.
- **The weekly gap and the account-level estimand disagree on size at T2** (section 5). The weekly gap is a ratio of group means, which the largest accounts dominate; the account-level estimand gives each account equal weight. At T2 the typical politician lost a little more than the typical comparison Page (ratio 0.82), but the interval includes no difference. Only the median-views and non-video versions exclude 1.

## Draft text for the manuscript

*Methods.* To separate the policy from platform-wide changes in reach, we built a comparison group of large non-political Facebook Pages. Candidates were Brazilian Wikidata items with a Facebook username, ranked by their 2020 Portuguese Wikipedia pageviews, a measure of popularity taken before the policy and outside Facebook. We kept Pages whose Wikidata type and Meta Content Library categories both placed them in a non-political family (brands, entertainment, music, sport, culture), excluding ambiguous cases, and selected 66 within the query budget (314,306 posts, January 2021 to December 2025). Two coders independently reviewed a random 50 of them using each Page's five most-viewed pre-policy posts. Neither flagged any Page as political. We then estimated the change in the weekly gap between politicians' and comparison Pages' log mean views per post at each of Meta's announced dates, controlling for election campaigns, with Newey-West standard errors. Reshares were excluded in both groups. Because changes affecting the whole platform cancel out in the gap, a step in it is specific to political accounts.

*Results.* Relative to the comparison Pages, legislators' reach per post fell by 37% at Meta's initial tests and by a further 32% at the October 2021 expansion (both p < .001). It fell another 25% at the April 2023 de-emphasis of engagement signals (p = .001), then rose by 153% after the January 2025 reversal (p < .001). The global implementation of July 2022 produced no politics-specific change. The comparison Pages also lost reach over the period, though less, and did not rebound at the reversal. The pattern holds at the data-driven breakpoints reported above (gap −37%, −29% and +262% at T1, T2 and T3), although part of the T3 gap reflects a decline among the comparison Pages in early 2025.

## Reproduce

`~/shared/brpol/r39_comparison/r39_analysis_BR.ipynb` (cells 2–6), which embeds `its_meta_dates.R` from this repository. It makes no MCL calls and spends no budget. It needs the manuscript's `weekly_aggregation_*.rds` and `cleaned_posts_*.rds` in the analyst's home, and `BR/comparison_weekly_BR.rds` and `BR/comparison_posts_BR.rds` in the shared folder. Clear the outputs before saving the notebook.
