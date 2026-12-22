# Results, Italy (version 3)

Specification: `plan_it_v3.md`, merged 22 December 2026 before this run.

## 1. Breakpoints: validity and reliability, paper's window

This section uses the published weekly file. Section 3 repeats it with the posts the paper removed for missing reaction counts.

`breakpoint_sensitivity.R` (commit b6eedb1), run in the SRE on 22 December 2026. Re-elected MPs, 281 accounts, 256 weeks from 3 January 2021. Log and figures are in `shared/itapol/r39_comparison/v3/`. The script reproduces the paper's dates exactly: 19 Sep 2021, 1 Jan 2023, 9 Mar 2025. A date is the last week *before* the change.

**Summary.** No date meets the threshold fixed in advance (found in at least 80% of split-halves). The dates also depend on the minimum segment. The large fall and later recovery of views are visible in every politicians' group except the Extremists, whose recovery is small, but the data do not support three sharply dated events.

### Table A1. Dates by minimum segment (detections)

| Specification | T1 | T2 | T3 | Retained |
| --- | --- | --- | --- | --- |
| Bai-Perron, 38 weeks (main) | 19 Sep 2021 (5) | 1 Jan 2023 (13) | 9 Mar 2025 (9) | 4 |
| Bai-Perron, 25, 12 and 6 weeks | 30 Jun 2021 (4) | 4 Dec 2022 (11) | 15 Dec 2024 (7) | 6 |
| Matched, 38 weeks | 19 Sep 2021 (6) | 14 Nov 2021 (2) | 1 Jan 2023 (8) | 3 |
| Matched, 25 weeks | 20 Jun 2021 (5) | 21 Dec 2022 (6) | 15 Dec 2024 (4) | 5 |
| Matched, 12 weeks | 20 Jun 2021 (5) | 7 Dec 2022 (6) | 15 Dec 2024 (5) | 6 |

With 38 weeks, Bai-Perron can place breaks only from 19 Sep 2021 to 2 Mar 2025. T1 is on the first admissible date and moves 11 to 13 weeks earlier when that limit is relaxed.

### Table A2. Breaks without the cap of three, BIC / LWZ

| Minimum segment | Views | Reactions | Shares | Comments |
| --- | --- | --- | --- | --- |
| 38 weeks | 3 / 3 | 3 / 3 | 3 / 3 | 4 / 2 |
| 25 weeks | 4 / 4 | 6 / 3 | 4 / 4 | 6 / 4 |
| 12 weeks | 9 / 4 | 8 / 7 | 6 / 5 | 7 / 7 |
| 6 weeks | 9 / 6 | 11 / 8 | 10 / 6 | 8 / 7 |

### Table A3. Retained breakpoints without the cap

| Minimum segment | Number | Dates (+ inside an election window) |
| --- | --- | --- |
| 38 weeks | 5 | 19 Sep 2021; 14 Nov 2021; 1 Jan 2023; 23 Jun 2024+; 9 Mar 2025 |
| 25 weeks | 5 | 20 Jun 2021; 16 Jan 2022; 1 Jan 2023; 15 Dec 2024; 6 Apr 2025 |
| 12 weeks | 11 | see Table A4 |
| 6 weeks | 13 | 7 Feb, 16 May, 20 Jun, 12 Sep and 14 Nov 2021; 6 Feb, 18 Sep+ and 13 Nov+ 2022; 15 Jan and 20 Aug 2023; 15 Dec 2024; 6 Apr and 14 Sep 2025 |

### Table A4. Mean weekly views per post, every retained breakpoint a phase (12 weeks, no cap)

| Phase starts | Weeks | Re-elected MPs | New MPs | Prominent politicians | Extremists |
| --- | --- | --- | --- | --- | --- |
| 3 Jan 2021 | 19 | 59,407 | 30,132 | 89,894 | 13,263 |
| 16 May 2021 | 5 | 49,121 | 25,540 | 72,700 | 11,325 |
| 20 Jun 2021 | 12 | 46,531 | 24,800 | 82,201 | 11,889 |
| 12 Sep 2021 | 9 | 34,110 | 21,408 | 70,848 | 10,532 |
| 14 Nov 2021 | 12 | 30,028 | 16,618 | 55,856 | 13,271 |
| 6 Feb 2022 | 32 | 21,647 | 15,639 | 43,244 | 12,324 |
| 18 Sep 2022 + | 8 | 35,607 | 24,642 | 48,042 | 11,610 |
| 13 Nov 2022 + | 23 | 17,768 | 15,584 | 42,434 | 13,305 |
| 23 Apr 2023 | 17 | 16,605 | 13,694 | 41,889 | 11,945 |
| 20 Aug 2023 | 69 | 12,996 | 11,695 | 32,615 | 8,064 |
| 15 Dec 2024 | 16 | 21,357 | 25,030 | 44,057 | 7,840 |
| 6 Apr 2025 | 34 | 36,376 | 41,099 | 58,487 | 9,428 |

For re-elected MPs the fall is a staircase from spring 2021 to August 2023, not one drop. The recovery has two steps, around 15 December 2024 and 6 April 2025. T3 (9 March 2025) lies between them. The first step comes before Meta's announcement of 7 January 2025.

### Reliability

| Test | T1 | T2 | T3 |
| --- | --- | --- | --- |
| Parameter grid, share of 96 settings within 30 days | .76 | .93 | .98 |
| Split-halves: found in a random half of the accounts (200 splits) | .54 | .62 | .76 |
| Split-halves: found in both halves | .10 | .30 | .56 |
| Block bootstrap: found within 30 days (500 draws) | .97 | .87 | 1.00 |
| Simulated true break at the date, recovered (500 series) | .97 | .86 | 1.00 |

- **False breaks.** On 500 simulated series with no break and the observed autocorrelation (.53 to .62), the procedure keeps at least one breakpoint in 89%, 2.3 on average, and three or more in 42%. Agreement of the two algorithms is therefore weak evidence by itself.
- **Real breaks are found.** Breaks of the observed size are recovered in 86% to 100% of simulations, also when moved by 20 weeks (88% to 99%). The problem is false positives, not missed breaks.

### Cautions

- The bootstrap and the recovery test assume that the three phases are right, so they measure precision *given* the model. The split-halves do not, and are the stricter test.
- The 30-day window counts neighbours: T3's .98 in the grid includes settings that find 6 April 2025, 28 days later.
- The false-break rate may be overstated, since smaller real shifts left in the residuals raise the autocorrelation. It does not test the size of the steps; the observed ones may be larger than the false ones.
- These series contain politicians only. They say nothing yet about whether the fall was specific to politics.

Next: the same tests on January 2020 to November 2026, where T1 is no longer at the edge.

## 2. Comparison group: audit

Two coders independently coded a random 50 of the 187 comparison Pages (22 December 2026). Both coded all 50 as not political.

- Agreement 100%. Cohen's kappa is undefined, because only one category was used.
- No Page is dropped. With 0 of 50 political, at most 9 of the 187 (5%) are likely to be (one-sided 95% bound, sampling without replacement).
- Four of the 50 post in English. They stay in the comparison group; test A is repeated with Italian-language Pages only.

## 3. Posts with missing reaction counts: effect on the results

Meta often returns posts with 10,000 or more reactions without the reaction count, and the paper removed posts without it. The new rule keeps them (`plan_it_v3.md`, 22 December 2026). `join_v3.R` and `run_paper_window.R`, run in the SRE on 22 December 2026; logs and figures in `shared/itapol/r39_comparison/v3/new_rule/` and `published_rule/`. Under the published rule, the joined file reproduces the paper's weekly means exactly in the 243 weeks that come from the paper's own reading.

Three versions are compared: the paper's file; the joined file under the paper's rule, where September-November 2025 was read again in December 2026; and the joined file under the new rule. Restored posts up to August 2025: 23,013, of which 12,128 from the nine added accounts.

**Nine added accounts.** The new rule includes the 9 accounts the paper's cleaning removed completely (3 re-elected MPs, 3 new MPs, 3 prominent politicians). Their posts of 2020 (2,522) and September-December 2025 (984) were collected on 22 December 2026. The joined file has 3,063,567 politicians' posts. An earlier run on the same day, without them, gave the same dates and nearly the same figures; the differences are listed at the end of this section. The version under the paper's rule does not include them, and its results are identical to the earlier run.

### Mean weekly views by phase, at the paper's breakpoints

| Group | Version | T0 | T1 | T2 | T3 | T1 vs T0 | T2 vs T0 | T3 vs T2 | T3 vs T0 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Re-elected MPs | paper | 52,826 | 25,963 | 14,794 | 35,415 | -50.9% | -72.0% | +139.4% | -33.0% |
| | new rule | 67,627 | 29,427 | 15,786 | 36,689 | -56.5% | -76.7% | +132.4% | -45.7% |
| New MPs | paper | 27,574 | 17,651 | 13,525 | 40,845 | -36.0% | -51.0% | +202.0% | +48.1% |
| | new rule | 29,273 | 20,846 | 14,157 | 41,311 | -28.8% | -51.6% | +191.8% | +41.1% |
| Prominent politicians | paper | 84,317 | 49,001 | 36,232 | 58,064 | -41.9% | -57.0% | +60.3% | -31.1% |
| | new rule | 93,721 | 53,515 | 38,038 | 60,396 | -42.9% | -59.4% | +58.8% | -35.6% |
| Extremists | paper | 12,491 | 12,144 | 9,402 | 9,296 | -2.8% | -24.7% | -1.1% | -25.6% |
| | new rule | 13,486 | 14,149 | 9,982 | 9,647 | +4.9% | -26.0% | -3.4% | -28.5% |

Means of the weekly means; the paper's text may average differently, so its percentages can differ by a few tenths to a few points.

### Breakpoints

| Test | Published file (section 1) | Joined, paper's rule | Joined, new rule |
| --- | --- | --- | --- |
| T1 / T2 / T3 | 19 Sep 2021 / 1 Jan 2023 / 9 Mar 2025 | 19 Sep 2021 / 1 Jan 2023 / 5 Mar 2025 | 19 Sep 2021 / 1 Jan 2023 / 9 Mar 2025 |
| Parameter grid, 96 settings | .76 / .93 / .98 | .82 / .91 / .52 | 1.00 / .93 / 1.00 |
| Found in a random half of the accounts | .54 / .62 / .76 | .54 / .62 / .75 | .69 / .53 / **.84** |
| Found in both halves | .10 / .30 / .56 | .10 / .28 / .54 | .38 / .14 / .69 |
| Block bootstrap, within 30 days | .97 / .87 / 1.00 | .97 / .86 / 1.00 | .98 / .87 / 1.00 |
| Recovery of a true break | .97 / .86 / 1.00 | .97 / .88 / 1.00 | .99 / .89 / 1.00 |
| Series without a break: at least one false / three or more | .89 / .42 | .87 / .39 | .89 / .44 |

- The three dates do not change. T3 now meets the threshold fixed in advance (80% of split-halves); T1 and T2 do not.
- T1 is still on the first date the 38-week segment allows, and moves to 11 July 2021 with shorter segments.
- The false-break rate is as high as before, so a retained breakpoint is still weak evidence by itself.
- With shorter segments the recovery still has two steps, 15 December 2024 and 6 April 2025 (12 weeks; the first is 22 December 2024 with 25 weeks).

### Politicians against comparison Pages, weekly views, own posts

Change in the gap at each Meta date (Newey-West p):

| Date | Paper's rule | New rule |
| --- | --- | --- |
| First tests, Feb 2021 (Italy not named) | -29% (p < .001) | -25% (p < .001) |
| European expansion, Oct 2021 | -43% (p < .001) | -47% (p < .001) |
| Global implementation, Jul 2022 | -22% (p = .19) | -23% (p = .16) |
| Engagement de-emphasis, Apr 2023 | -1% (p = .96) | -6% (p = .69) |
| User controls, Sep 2024 | +3% (p = .82) | +11% (p = .40) |
| Reversal, Jan 2025 | +113% (p < .001) | +120% (p < .001) |

- The picture is the same under both rules: politicians lose relative reach in 2021 and regain it in 2025.
- February 2021 is still a significant fall at a date when Italy was not named. This is not yet the causal test, which uses accounts and the full window to November 2026.
- Free breakpoints on the gap (own posts, new rule): 16 January 2022 [26 December 2021, 30 January 2022] and 16 February 2025 [2 February, 2 March 2025]. No interval covers a Meta date.

### Effect of the nine accounts

| Result, new rule | Without them | With them |
| --- | --- | --- |
| T1 / T2 / T3 | 19 Sep 2021 / 1 Jan 2023 / 9 Mar 2025 | the same |
| Re-elected MPs, T2 vs T0 | -76.8% | -76.7% |
| New MPs, T2 vs T0 | -51.3% | -51.6% |
| Prominent politicians, T2 vs T0 | -59.3% | -59.4% |
| T3 found in a random half of the accounts | .86 | .84 |
| T2 found in a random half of the accounts | .50 | .53 |
| Weekly gap at the Meta dates | -25, -47, -23, -6, +11, +120% | the same, rounded |

### Caution on reactions

Reaction results stay biased under both rules, because the largest counts are the ones missing. They should not be read as a second, independent measure of the loss.
