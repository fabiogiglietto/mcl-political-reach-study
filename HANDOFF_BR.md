# Comparison Pages for Brazil: handoff

The procedure for reviewer request R3.9 (Media and Communication 13549, "When Platforms Demote Politics") was designed and first run on Italy on 14–15 December 2026. This file describes where Brazil stands and what is left to do. Full rationale: `plan_v2.md`. Branch: `feat/comparison-pages-v2`.

## What the procedure does

1. **Frame (done, outside the SRE).** `frame_wikidata.R` takes Wikidata items tied to Brazil that have a Facebook username, removes political, news, dead and dissolved items, and ranks the rest by 2020 pt.wikipedia pageviews. It also gives each one a family from public Wikidata: music, sport, entertainment, brand, culture, or *screen*/*drop*.
2. **Producer list (done).** The top 1,000 were imported in the Content Library UI as "R3.9 comparison BR - Wikidata 2020 pageviews"; MCL matched 831. API list ID: **`2026-12-14-ghue`**.
3. **Discovery (`comparison_pages_v2.R`, about 1,000 rows of budget for the audit previews; estimates are free).** Reads the list, looks up the Pages, keeps those whose Wikidata family is non-political and whose MCL categories agree, sizes them with free estimates and picks Pages round-robin by family up to the row target. **No hand coding** except step 5.
4. **Audit (the only coding).** Two coders mark 50 random selected Pages *ok* or *political* from their five most-viewed T0 posts. Pages both flag are removed.
5. **Collection (`collect_v2.R`, spends budget).** Pages packed into a few jobs per year (first-fit, each re-estimated and halved until it fits), guarded against resubmission; downloads; the paper's view imputation; the weekly series as in the paper, with own-post columns.
6. **Analysis (`its_meta_dates.R`, no budget).** Meta's dates as fixed interventions on the gap between politicians and comparison Pages (Part 2), and on **own posts only** in both groups (Part 3, the main specification since 15 December).

Italy, for reference (14 December, 400,000-row target):

| | Pages |
| --- | --- |
| In the producer list / returned by MCL | 841 / 828 |
| Dropped: MCL category / Wikidata family | 32 / 31 |
| Excluded: ambiguous Wikidata family / comedy-talk category / not matched by username | 87 / 1 / 42 |
| Kept | 635 (brand 152, music 222, sport 143, entertainment 100, culture 18) |
| Estimated before the target was reached / skipped for 0 posts in a phase | 212 / 24 |
| **Selected** | **187** (music 47, sport 43, brand 42, entertainment 38, culture 17), about 398,600 estimated rows |
| Selected Pages that have run political or issue ads (flagged) | 30 |

Italian collection (14–15 December): 10 packed jobs in LIVE mode, 339,044 posts, 256 weeks; 5 of 187 Pages fail the activity filter; 13 posts without a Page (Stories) dropped. Budget used went from 7,000 to 346,000 rows.

Italian results, gap test at Meta's dates on own posts: initial tests −28%, European expansion −40%, reversal +119% (all p < .001); the July 2022 global step (−23%, p = .15) is not robust; the April 2023 drop hit all Pages alike. Imputing views does not change this. Details: `plan_v2.md`, "Correction and robustness" and "Imputation".

## Status for Brazil (15 December)

Discovery and collection are **done**, run by Fabio's account, so your budgets are untouched. What is left for you is the audit, then the analysis.

| | Brazil |
| --- | --- |
| Kept after the classification | 611 Pages (music 242, sport 139, entertainment 124, brand 94, culture 12) |
| **Selected** | **66** (brand, entertainment, music and sport 14 each; culture 10) |
| Collection | 10 LIVE jobs, **314,306 posts**, 260 weeks; 1 of 66 Pages fails the activity filter |

Order changed from Italy: the posts were collected **before** the audit, for all 66 Pages. Pages the audit removes are dropped at analysis.

Everything is in the team's shared folder, `~/shared/brpol/r39_comparison/`:

| Path | What |
| --- | --- |
| `BR/comparison_posts_BR.rds` | The 314,306 posts (41 MB) |
| `BR/comparison_weekly_BR.rds` | Weekly series, as in the paper, with own-post columns |
| `BR/audit.csv`, `BR/audit_posts.rds` | The 50 random Pages for the audit and their five most-viewed T0 posts |
| `BR/jobs_ledger.csv`, `BR/estimates.rds`, `BR/pages.rds`, ... | Job ids and discovery outputs |
| `r39_comparison_BR_discovery_and_collection.ipynb` | The notebook that produced all of the above |
| `r39_audit_coder1_BR.ipynb`, `r39_audit_coder2_BR.ipynb` | The coding tool, one notebook per coder |

The shared folder survived the monthly wipe on Fabio's account, but it is a small (5 GB) volume used by the whole team: do not write large files there.

## The audit (the only coding)

Coder 1 opens `r39_audit_coder1_BR.ipynb`, coder 2 `r39_audit_coder2_BR.ipynb`. Each notebook explains itself:

1. Run the first code cell. A coding tool appears below it: one Page at a time, its name, categories and five most-viewed posts from before the policy period.
2. Click **Not political** or **Political**, and add a note when unsure. "Political" means the Page regularly carries political or social-issue content (parties, elections, government, policy, activism); judge the Page as a whole. Each click is saved at once to `BR/audit_coder1.csv` or `BR/audit_coder2.csv`, and the badge at the top turns green.
3. You can stop and come back: rerun the cell and it resumes at the first uncoded Page.
4. Code independently. The tool does not show the other coder's choices; do not compare before both are done.
5. When **both** are done, either of you runs the last cell, `audit_results(...)`. It writes both codes into `BR/audit.csv` and prints the shares flagged, agreement and Cohen's kappa.

Then: Pages that **both** coders flag are removed. If **either** coder flags more than about 10%, stop and tell the team: the selection rules get tightened before the analysis.

Leave the notebooks without outputs when you close them (Edit → Clear Outputs of All Cells, then save), so post text is not stored in the shared files.

## The analysis

In a new R notebook: set `COUNTRY <- "BR"`, `WEEKLY_FILE` (the paper's Brazilian `weekly_aggregation_*.rds`) and `COMP_FILE <- "~/shared/brpol/r39_comparison/BR/comparison_weekly_BR.rds"`, then paste `its_meta_dates.R`. Part 3 also needs the politicians' `cleaned_posts_*.rds` in the same folder as `WEEKLY_FILE`, with `views_imputed`, `post_owner.id` and `surface.id`; it is skipped if missing. Report the own-posts gap as the main result. The script uses `strucchange` (install it from the SRE's CRAN mirror if needed). Check `PHASE_CUTS$BR` in `collect_v2.R` against the manuscript's Brazilian phase dates.

The audit (15 December) removed nothing: 0 of 49 Pages coded by both coders were flagged by either, so `comparison_weekly_BR.rds` is final and needs no rebuild. If the politicians' group in the Brazilian weekly file is not called `MPs_Reelected` or `MPs`, also set `POL_GROUP` (one of `unique(readRDS(WEEKLY_FILE)$main_list)`); the script stops and says so otherwise.

Rules that are not optional: post-level data never leaves the SRE, only counts, tables and figures exported as images. The SRE deletes every non-notebook file in home on the 1st of the month.

## How discovery and collection were run (for the record)

1. Cell 1: `COUNTRY <- "BR"`, `LIST_ID <- "2026-12-14-ghue"`, `OUT_ROOT <- "/home/jovyan/shared/brpol/r39_comparison"`, then the content of `data/frame/rank_BR.R`.
2. Cell 2: `comparison_pages_v2.R` (discovery; under an hour, about 1,000 rows for the audit previews). Budget line before it: limit 1,000,000, used 346,000, target 400,000 rows.
3. Cell 3: `FINAL_IDS <- final$id` (all 66 selected Pages, before the audit); `COLLECT_DIR <- "/home/jovyan/r39_work/BR/collection"` so the raw job files stay off the shared volume; `JOB_MODE <- "LIVE"` (the account holds 100 snapshots); the two imputation functions from `scripts/utils.R`; then `collect_v2.R`. Estimated 374,200 rows in 10 jobs.
4. The two outputs and the job ledger were copied into `BR/` in the shared folder.

## Files

| File | Role |
| --- | --- |
| `frame_wikidata.R` | Frame and families from Wikidata (outside the SRE; already run) |
| `data/frame/producer_import_BR.csv` | The 1,000 URLs imported as the producer list |
| `data/frame/rank_BR.R` | `RANK_USERNAMES` and `RANK_FAMILY` for cell 1 |
| `comparison_pages_v2.R` | Steps 1–5, about 1,000 rows |
| `audit_tool.R` | The coding tool embedded in the coder notebooks, and `audit_results()` |
| `collect_v2.R` | Collection, imputation and weekly series; spends budget |
| `its_meta_dates.R` | Analysis: Meta's dates on politicians, the gap, and own posts only; no budget |
| `scripts/utils.R` | The paper's imputation; copy its two functions into the SRE |
| `mock/run_mock.R` | Offline test of both scripts (`Rscript mock/run_mock.R`) |
| `plan_v2.md` | Design, rules, budget, analysis plan |
