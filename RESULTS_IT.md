# Results, Italy (version 3)

Specification: `plan_it_v3.md`, merged 22 December 2026 before this run.

## 1. Breakpoints: validity and reliability, paper's window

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
