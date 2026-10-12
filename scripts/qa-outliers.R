# Screen every LEA-year for arrest counts that look like reporting errors (#22),
# and write what the screen finds to data/qa/. See data/qa/README.md.
#
# Reads the targets store. The second table also reads the draws DB
# (export/db/crdc_arrests.duckdb), so run it on the machine that holds the
# model run; without that file the script writes the first table only.
#
# A script may read the store; the read contract (R/check_read_contract.R)
# covers the root .qmd files only.
#
# Usage: Rscript scripts/qa-outliers.R

suppressPackageStartupMessages({
  library(dplyr)
  library(targets)
})
tar_source(c("R/funs.R", "R/crdc_waves.R", "R/crosswalk.R"))

OUT_DIR <- "data/qa"
DRAWS_DB <- "export/db/crdc_arrests.duckdb"

# Two screens, each naming a pattern rather than a verdict.
RATE_MIN_ARRESTS <- 50    # high rate: at least this many arrests,
RATE_PER_1000    <- 50    #   and at least 5% of the reporting cells' students
JUMP_MIN_ARRESTS <- 200   # jump: the larger wave has at least this many,
JUMP_MULTIPLE    <- 10    #   and (larger + 1) / (smaller + 1) is 10 or more
# Annotation, not a screen: arrests within 1% of referrals, the pattern of one
# number entered in both fields. Many large districts report this every wave.
MATCH_TOLERANCE  <- 0.01

write_qa <- function(df, name) {
  path <- file.path(OUT_DIR, paste0(name, ".csv"))
  utils::write.csv(df, path, row.names = FALSE, na = "")
  cli::cli_alert_success("{path}: {nrow(df)} row{?s}")
  invisible(df)
}

# --- 1. LEA-year screen ------------------------------------------------------

# LEA-year totals: the all-students cell of the LEA collapse (schools offering
# grade 7 or higher), which sums reporting cells only, over those cells'
# enrollment (decision 0001).
lea <- suppressMessages(crdc_lea_collapse(tar_read(combined_model_data))) |>
  filter(RACE == "TOTAL", SEX == "TOTAL") |>
  transmute(YEAR, LEA_STATE, LEAID, LEA_NAME, arrests = ARRESTS,
            referrals = REFERRALS, arr_enroll = stu_enroll)

national <- lea |>
  group_by(YEAR) |>
  summarise(national_per_1000 = 1000 * sum(arrests, na.rm = TRUE) /
              sum(arr_enroll[!is.na(arrests)]), .groups = "drop")

wave_order <- sort(unique(lea$YEAR))   # "15-16" ... "23-24", oldest first
lea <- lea |>
  left_join(national, by = "YEAR") |>
  mutate(per_1000 = ifelse(arr_enroll > 0, 1000 * arrests / arr_enroll, NA_real_)) |>
  group_by(LEAID) |>
  arrange(match(YEAR, wave_order), .by_group = TRUE) |>
  mutate(prev_year = lag(YEAR), prev_arrests = lag(arrests),
         next_year = lead(YEAR), next_arrests = lead(arrests)) |>
  ungroup()

jump <- function(a, b) {
  !is.na(a) & !is.na(b) & pmax(a, b) >= JUMP_MIN_ARRESTS &
    (pmax(a, b) + 1) / (pmin(a, b) + 1) >= JUMP_MULTIPLE
}

pooled <- distinct(tar_read(three_year_data)$data, YEAR, LEAID)
recent <- distinct(tar_read(recent_data)$data, YEAR, LEAID)

screen <- lea |>
  mutate(
    high_rate = !is.na(arrests) & arrests >= RATE_MIN_ARRESTS &
      !is.na(per_1000) & per_1000 >= RATE_PER_1000,
    jump_from_previous = jump(arrests, prev_arrests),
    jump_to_next = jump(arrests, next_arrests),
    arrests_match_referrals = !is.na(arrests) & !is.na(referrals) &
      referrals > 0 & abs(arrests - referrals) <= MATCH_TOLERANCE * referrals) |>
  filter(high_rate | jump_from_previous | jump_to_next) |>
  mutate(
    flagged_on = gsub(" +", "; ", trimws(paste(
      ifelse(high_rate, "high_rate", ""),
      ifelse(jump_from_previous, "jump_from_previous", ""),
      ifelse(jump_to_next, "jump_to_next", "")))),
    in_pooled_sample = paste(YEAR, LEAID) %in% paste(pooled$YEAR, pooled$LEAID),
    in_recent_sample = paste(YEAR, LEAID) %in% paste(recent$YEAR, recent$LEAID)) |>
  select(YEAR, LEA_STATE, LEAID, LEA_NAME, arrests, referrals, arr_enroll,
         per_1000, national_per_1000, prev_year, prev_arrests, next_year,
         next_arrests, flagged_on, arrests_match_referrals, in_pooled_sample,
         in_recent_sample) |>
  arrange(LEA_STATE, LEAID, match(YEAR, wave_order))
write_qa(screen, "outlier_lea_years")

# --- 2. What the models estimate for the flagged LEA-years ------------------

# LEA-year totals are summed per draw across the race-by-sex cells, then
# summarized; cells outside a model's sample are absent from its draws.
if (file.exists(DRAWS_DB)) {
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = DRAWS_DB, read_only = TRUE)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  duckdb::duckdb_register(con, "flagged", distinct(screen, YEAR, LEAID))
  est <- DBI::dbGetQuery(con, "
    WITH per_draw AS (
      SELECT d.YEAR, d.LEAID, d.model_id, d.subgroup_id, d.draw_id,
             SUM(d.pred) AS pred, COUNT(*) AS n_cells
      FROM predicted_draws d JOIN flagged f USING (YEAR, LEAID)
      WHERE d.model_id LIKE 'unified_%'
      GROUP BY ALL)
    SELECT YEAR, LEAID, model_id, MAX(n_cells) AS cells_modeled,
           quantile_cont(pred, 0.5) AS est_median,
           quantile_cont(pred, 0.025) AS est_q025,
           quantile_cont(pred, 0.975) AS est_q975
    FROM per_draw GROUP BY ALL ORDER BY LEAID, YEAR, model_id")
  # Observed arrests in the cells the models see (four races by two sexes),
  # which can be fewer than the all-students total above.
  modeled_cells <- bind_rows(tar_read(three_year_data)$data,
                             tar_read(recent_data)$data) |>
    distinct(YEAR, LEAID, RACE, SEX, ARRESTS) |>
    group_by(YEAR, LEAID) |>
    summarise(observed_modeled_cells = sum_reported(ARRESTS), .groups = "drop")
  est <- screen |>
    select(YEAR, LEA_STATE, LEAID, LEA_NAME, arrests_all_students = arrests) |>
    inner_join(modeled_cells, by = c("YEAR", "LEAID")) |>
    inner_join(est, by = c("YEAR", "LEAID"))
  write_qa(est, "outlier_lea_years_estimates")
} else {
  cli::cli_alert_warning("{DRAWS_DB} not found; skipped outlier_lea_years_estimates")
}
