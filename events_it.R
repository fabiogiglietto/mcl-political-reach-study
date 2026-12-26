# =============================================================================
# Italy, January 2020 - November 2026: fixed dates (plan_it_v3.md)
#
# Read by its_meta_dates.R, estimand_account.R and did_account.R, so that the
# three use the same windows. Settings only: no data, no MCL calls.
# =============================================================================
wk_of <- function(x) { x <- as.Date(x); x - as.integer(format(x, "%w")) }     # Sunday week start
WIN_LONG <- as.Date(c("2020-01-05", "2026-11-22"))      # first and last week start, 360 weeks
WIN_PAPER <- as.Date(c("2021-01-03", "2025-11-23"))     # the paper's 256 weeks
# Elections: official start to a week after the vote. Referendums: 30 days before
# the vote to a week after. The government crisis: Italia Viva leaves on
# 13 January 2021, the Draghi government is sworn in on 13 February.
EVENTS_IT <- list(ref_2020 = c("2020-08-21", "2020-09-28"), crisis_2021 = c("2021-01-13", "2021-02-13"),
                  general_2022 = c("2022-08-01", "2022-10-01"), eu_2024 = c("2024-05-01", "2024-06-15"),
                  ref_2025 = c("2025-05-09", "2025-06-16"), ref_2026 = c("2026-02-20", "2026-03-30"))
# Meta's page never names Italy. February 2021 (Canada, Brazil, Indonesia, US) is a placebo date.
PLACEBO_IT <- "initial_tests"
# "As of today" on Meta's page, 6 October 2025: no more political ads in the EU.
EU_ADS_END <- "2025-10-06"
in_event <- function(week, events = EVENTS_IT) {        # name of the event a week falls in, or NA
  out <- rep(NA_character_, length(week)); week <- as.Date(week)
  for (e in names(events)) out[week >= wk_of(events[[e]][1]) & week <= as.Date(events[[e]][2])] <- e
  out
}
