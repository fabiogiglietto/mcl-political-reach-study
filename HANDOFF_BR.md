# Comparison Pages for Brazil: handoff

The procedure for reviewer request R3.9 (Media and Communication 13549, "When Platforms Demote Politics") was designed and first run on Italy on 14 December 2026. This file is everything needed to run it for Brazil. Full rationale: `plan_v2.md`. Branch: `feat/comparison-pages-v2`.

## What the procedure does

1. **Frame (done, outside the SRE).** `frame_wikidata.R` takes Wikidata items tied to Brazil that have a Facebook username, removes political, news, dead and dissolved items, and ranks the rest by 2020 pt.wikipedia pageviews. It also gives each one a family from public Wikidata: music, sport, entertainment, brand, culture, or *screen*/*drop*.
2. **Producer list (done).** The top 1,000 were imported in the Content Library UI as "R3.9 comparison BR - Wikidata 2020 pageviews"; MCL matched 831. API list ID: **`2026-12-14-ghue`**.
3. **Discovery (`comparison_pages_v2.R`, about 1,000 rows of budget for the audit previews; estimates are free).** Reads the list, looks up the Pages, keeps those whose Wikidata family is non-political and whose MCL categories agree, sizes them with free estimates and picks Pages round-robin by family up to the row target. **No hand coding** except step 5.
4. **Audit (the only coding).** Two coders mark 50 random selected Pages *ok* or *political* from their five most-viewed T0 posts. Pages both flag are removed.
5. **Collection (`collect_v2.R`, spends budget).** SNAPSHOT jobs per Page × year, guarded against resubmission; downloads; the weekly series as in the paper.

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

## Before you start

- **Same MCL account or not?** The API list ID and the query budget belong to an account. If you work from a **different** account, import `data/frame/producer_import_BR.csv` yourself in the Content Library UI (Producer lists → Add → Import from CSV), then *View* → the arrow next to *Share* → **Create API list ID**, and use your ID as `LIST_ID`.
- **Budget.** Read it in the SRE (`budgets`, or the UI's Account details). The default is 500,000 rows per rolling 7 days; a temporary raise was requested from Meta on 14 December (ticket PPX-2139). The script targets min(400,000, 80% of headroom) unless you set `TARGET_ROWS`.
- **Rules that are not optional.** Post-level data never leaves the SRE: only counts, tables and figures, exported as images. The SRE deletes every file except notebooks on the 1st of the month, so keep the inputs and `FINAL_IDS` in notebook cells, and download every job in the month you submit it. Deleting a job does not refund its budget.

## Steps in the SRE

Open a new R notebook and add these cells.

**Cell 1, inputs.**

```r
COUNTRY <- "BR"
LIST_ID <- "2026-12-14-ghue"   # or your own API list ID
# then paste the whole content of data/frame/rank_BR.R here:
# RANK_USERNAMES <- c(...)  and  RANK_FAMILY <- c(...)
```

**Cell 2, discovery.** Paste the whole of `comparison_pages_v2.R` and run it. It takes under an hour (about 1 call a second: Page lookups, then 4 estimates per Page until the target, then 50 previews). Read only the aggregate printouts: list counts, Pages not returned, unmatched, the category table, the classification table, the budget line and the selection by family. It writes `comparison_pages/BR/audit.csv`.

**Audit.** Open `comparison_pages/BR/audit.csv` in the SRE. For each of the 50 Pages, read the five posts in `audit_posts.rds` (`readRDS(...) |> dplyr::filter(surface_id == "<id>")`) and enter `ok` or `political` in `coder1`; the second coder fills `coder2` independently. "Political" means the Page regularly carries political or social-issue content (parties, elections, government, policy, activism). Save, rerun cell 2: it prints agreement, kappa and the share flagged, and a final `FINAL_IDS <- c(...)`. If either coder flags more than about 10%, stop and tell the team before collecting.

**Cell 3, `FINAL_IDS`.** Paste the printed `FINAL_IDS <- c(...)` into its own cell and run it.

**Cell 4, collection.** Read `collect_v2.R` in full first. Then paste and run it. It stops before submitting anything if the paper's fields do not come back or the budget does not fit. Submissions go at 1 a minute; downloads follow.

## A prompt for Claude Code

If you use Claude Code with the `mcl-agent` and `mcl-api` skills and a browser connected to the SRE:

> I am running the R3.9 comparison-Pages procedure for Brazil from the repository `mcl-political-reach-study`, branch `feat/comparison-pages-v2`. Read `HANDOFF_BR.md` and `plan_v2.md` first. I am logged into the Meta SRE in Chrome with an R notebook open. Paste three cells with the stage-and-paste method: `COUNTRY <- "BR"` with `LIST_ID <- "2026-12-14-ghue"`; the content of `data/frame/rank_BR.R`; then `comparison_pages_v2.R`. Run them and report only aggregates (counts and tables, never Page names or post text). Do not run `collect_v2.R` and do not submit any job until I say so. Do not screenshot anything that shows Meta data.

## Files

| File | Role |
| --- | --- |
| `frame_wikidata.R` | Frame and families from Wikidata (outside the SRE; already run) |
| `data/frame/producer_import_BR.csv` | The 1,000 URLs imported as the producer list |
| `data/frame/rank_BR.R` | `RANK_USERNAMES` and `RANK_FAMILY` for cell 1 |
| `comparison_pages_v2.R` | Steps 1–5, about 1,000 rows |
| `collect_v2.R` | Steps 6–7, spends budget |
| `mock/run_mock.R` | Offline test of both scripts (`Rscript mock/run_mock.R`) |
| `plan_v2.md` | Design, rules, budget, analysis plan |
