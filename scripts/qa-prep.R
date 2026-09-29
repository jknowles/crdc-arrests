# QA tables for the prep build (#10). Reads the targets store, so run it after
# scripts/run-prep.sh, and writes one CSV per table to data/qa/ for review
# before the models run. See data/qa/README.md for what each table holds.
#
# A script may read the store; the read contract (R/check_read_contract.R)
# covers the root .qmd files only.
#
# Usage: Rscript scripts/qa-prep.R

suppressPackageStartupMessages({
  library(dplyr)
  library(targets)
})
tar_source(c("R/funs.R", "R/crdc_waves.R", "R/crosswalk.R"))

OUT_DIR <- "data/qa"
FLAG_MOVE <- 0.25   # flag a state-level move above 25% between waves
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

waves <- crdc_waves()
recent <- waves[waves$year == RECENT_YEAR, ]
previous <- waves[match(RECENT_YEAR, waves$year) + 1, ]
stopifnot(nrow(recent) == 1, nrow(previous) == 1, !is.na(previous$year))

write_qa <- function(df, name) {
  path <- file.path(OUT_DIR, paste0(name, ".csv"))
  utils::write.csv(df, path, row.names = FALSE, na = "")
  cli::cli_alert_success("{path}: {nrow(df)} row{?s}")
  invisible(df)
}

pct_change <- function(new, old) ifelse(old > 0, (new - old) / old, NA_real_)

# --- 1. State by wave, the recent wave against the one before ---------------

# Arrest rate over reporting enrollment for one race, from school rows.
race_rate <- function(sch, race) {
  s <- sch[sch$RACE == race & sch$SEX == "TOTAL", ]
  scaled_rate(sum_reported(s$ARRESTS), sum(s$arr_enroll), scale_factor = 1000)
}

state_wave <- function(wave) {
  sch <- tar_read_raw(paste0("model_data_", wave$target_name))
  sch |>
    group_by(LEA_STATE) |>
    group_modify(function(s, key) {
      tt <- s[s$RACE == "TOTAL" & s$SEX == "TOTAL", ]
      bl <- race_rate(s, "BL")
      wh <- race_rate(s, "WH")
      tibble(schools = n_distinct(tt$COMBOKEY),
             schools_reporting_arrests = sum(!is.na(tt$ARRESTS) & tt$arr_enroll > 0),
             schools_with_arrests = sum(tt$ARRESTS > 0, na.rm = TRUE),
             arrests = sum_reported(tt$ARRESTS),
             referrals = sum_reported(tt$REFERRALS),
             bw_arrest_ratio = ifelse(!is.na(wh) & wh > 0, bl / wh, NA_real_))
    }) |>
    ungroup()
}

state_cols <- c("schools", "schools_reporting_arrests", "schools_with_arrests",
                "arrests", "referrals", "bw_arrest_ratio")
new <- state_wave(recent)
old <- state_wave(previous)
state_compare <- full_join(new, old, by = "LEA_STATE",
                           suffix = c("_recent", "_previous"))
for (col in state_cols) {
  state_compare[[paste0(col, "_change")]] <- pct_change(
    state_compare[[paste0(col, "_recent")]], state_compare[[paste0(col, "_previous")]])
}
change_cols <- paste0(state_cols, "_change")
state_compare$flagged <- apply(
  abs(as.matrix(state_compare[change_cols])) > FLAG_MOVE, 1, any, na.rm = TRUE)
state_compare$flagged_on <- apply(
  abs(as.matrix(state_compare[change_cols])) > FLAG_MOVE, 1,
  function(x) paste(sub("_change$", "", change_cols[which(x)]), collapse = "; "))
state_compare <- state_compare |>
  mutate(recent_wave = recent$year_full, previous_wave = previous$year_full,
         .after = LEA_STATE) |>
  arrange(desc(flagged), LEA_STATE)
write_qa(state_compare, "state_wave_compare")

# --- 2. Crosswalk match rates per wave, with NYC ------------------------------

crosswalk <- bind_rows(lapply(seq_len(nrow(waves)), function(i) {
  m <- tar_read_raw(paste0("ccd_match_", waves$target_name[i]))
  m$wave <- waves$year_full[i]
  m
})) |>
  mutate(match_rate = (matched_direct + recovered_by_crosswalk) / schools,
         nyc_match_rate = ifelse(nyc_schools > 0, nyc_matched / nyc_schools, NA_real_)) |>
  select(wave, everything(), -year)
write_qa(crosswalk, "crosswalk_match")

# --- 3. LEA-years with missing arrest data, per wave ---------------------------

combined <- tar_read(combined_model_data)

# Schools whose raw arrest cells carry -5 (action plan), -6 (force certified)
# or -3 (skip-logic failure; missing unless its instance count is zero).
reserve_schools <- bind_rows(lapply(seq_len(nrow(waves)), function(i) {
  raw <- tar_read_raw(paste0("lerefs_", waves$target_name[i]))
  # A file read with a numeric COMBOKEY lost its leading zeros; rebuild it as
  # reshape_le() does.
  if (any(nchar(as.character(raw$COMBOKEY)) != 12)) {
    raw$COMBOKEY <- fix_1516_crdc_combokey(
      stringr::str_pad(raw$LEAID, width = 7, side = "left", pad = "0"), raw$SCHID)
  }
  arr <- grep("^SCH_DISCW(O)?DIS_ARR_.*_[MF]$", names(raw), value = TRUE)
  v <- as.matrix(raw[arr])
  tibble(YEAR = waves$year[i], COMBOKEY = raw$COMBOKEY,
         any_minus5 = rowSums(v == -5, na.rm = TRUE) > 0,
         any_minus6 = rowSums(v == -6, na.rm = TRUE) > 0,
         any_minus3 = rowSums(v == -3, na.rm = TRUE) > 0)
}))

lea <- suppressMessages(crdc_lea_collapse(combined))
lea_tt <- lea |> ungroup() |> filter(RACE == "TOTAL", SEX == "TOTAL")

lea_reserve <- combined |>
  filter(RACE == "TOTAL", SEX == "TOTAL", highest_grade_offered >= 7) |>
  distinct(YEAR, LEAID, COMBOKEY) |>
  left_join(reserve_schools, by = c("YEAR", "COMBOKEY")) |>
  group_by(YEAR, LEAID) |>
  summarize(minus5_or_6_schools = sum(any_minus5 | any_minus6, na.rm = TRUE),
            minus3_schools = sum(any_minus3, na.rm = TRUE),
            .groups = "drop")

lea_status <- lea_tt |>
  left_join(lea_reserve, by = c("YEAR", "LEAID")) |>
  mutate(status = case_when(
    # A school reporting only cells with no students has nothing to model.
    is.na(ARRESTS) | stu_enroll == 0 ~ "no arrest data",
    share_enroll_reported < 1 ~ "partial",
    TRUE ~ "complete"))

missing_summary <- lea_status |>
  group_by(YEAR) |>
  summarize(lea_years = n(),
            complete = sum(status == "complete"),
            partial = sum(status == "partial"),
            no_arrest_data = sum(status == "no arrest data"),
            no_arrest_data_with_minus5_or_6 = sum(status == "no arrest data" &
                                                    minus5_or_6_schools > 0),
            no_arrest_data_with_minus3_only = sum(status == "no arrest data" &
                                                    minus5_or_6_schools == 0 &
                                                    minus3_schools > 0),
            partial_with_minus5_or_6 = sum(status == "partial" & minus5_or_6_schools > 0),
            .groups = "drop") |>
  left_join(reserve_schools |> group_by(YEAR) |>
              summarize(schools_minus5 = sum(any_minus5), schools_minus6 = sum(any_minus6),
                        schools_minus3 = sum(any_minus3)),
            by = "YEAR") |>
  arrange(desc(YEAR))
write_qa(missing_summary, "missing_lea_years_summary")

write_qa(lea_status |>
           filter(status == "no arrest data") |>
           select(YEAR, LEA_STATE, LEAID, LEA_NAME, enroll_all, minus5_or_6_schools,
                  minus3_schools) |>
           arrange(desc(YEAR), LEA_STATE, LEAID),
         "missing_lea_years")

# --- 4. Partial LEAs and their reporting share --------------------------------

partial <- lea_status |> filter(status == "partial")
write_qa(partial |>
           select(YEAR, LEA_STATE, LEAID, LEA_NAME, enroll_all,
                  reporting_enroll = stu_enroll, share_enroll_reported,
                  minus5_or_6_schools, minus3_schools) |>
           arrange(desc(YEAR), share_enroll_reported),
         "partial_leas")

write_qa(partial |>
           group_by(YEAR) |>
           summarize(partial_leas = n(),
                     share_min = min(share_enroll_reported),
                     share_p10 = quantile(share_enroll_reported, 0.10),
                     share_p25 = quantile(share_enroll_reported, 0.25),
                     share_median = median(share_enroll_reported),
                     share_p75 = quantile(share_enroll_reported, 0.75),
                     share_p90 = quantile(share_enroll_reported, 0.90),
                     share_max = max(share_enroll_reported),
                     .groups = "drop") |>
           arrange(desc(YEAR)),
         "partial_leas_share_summary")

# --- 5. LEA-years referral_model_data() drops ---------------------------------

recent_data <- tar_read(recent_data)$data
three_year_data <- tar_read(three_year_data)$data

dropped_lea_years <- function(data, covariates) {
  keep <- stats::complete.cases(data[covariates])
  data[!keep, ] |>
    group_by(YEAR, LEA_STATE, LEAID, LEA_NAME) |>
    summarize(rows_dropped = n(), .groups = "drop")
}
m2 <- dropped_lea_years(recent_data, "referral_rate")
m4 <- dropped_lea_years(three_year_data, "referral_rate")
m5 <- dropped_lea_years(three_year_data, M5_REFERRAL_COVARIATES) |>
  anti_join(m4, by = c("YEAR", "LEAID"))
referral_drops <- bind_rows(
  mutate(m2, models = "m2 (recent sample)"),
  mutate(m4, models = "m4 and m5 (pooled sample)"),
  mutate(m5, models = "m5 only (pooled sample)")) |>
  relocate(models) |>
  arrange(models, desc(YEAR), LEA_STATE, LEAID)
write_qa(referral_drops, "referral_model_drops")

# --- 6. NYC through the pipeline, by wave -------------------------------------

nyc_sch <- combined |>
  filter(crdc_leaid == NYC_CRDC_LEAID, RACE == "TOTAL", SEX == "TOTAL") |>
  group_by(YEAR) |>
  summarize(nyc_schools = n_distinct(COMBOKEY),
            nyc_geo_districts = n_distinct(LEAID),
            schools_reporting_arrests = sum(!is.na(ARRESTS) & arr_enroll > 0),
            arrests = sum_reported(ARRESTS), .groups = "drop")
nyc_model <- bind_rows(
  three_year_data |> filter(LEAID %in% combined$LEAID[combined$crdc_leaid == NYC_CRDC_LEAID]) |>
    distinct(YEAR, LEAID) |> count(YEAR, name = "geo_districts_in_pooled_sample"),
  recent_data |> filter(LEAID %in% combined$LEAID[combined$crdc_leaid == NYC_CRDC_LEAID]) |>
    distinct(YEAR, LEAID) |> count(YEAR, name = "geo_districts_in_recent_sample"))
nyc <- nyc_sch |>
  left_join(nyc_model |> group_by(YEAR) |>
              summarize(across(everything(), ~ sum(.x, na.rm = TRUE))), by = "YEAR") |>
  arrange(desc(YEAR))
write_qa(nyc, "nyc_by_wave")
