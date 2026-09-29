# The CRDC waves the pipeline models. This is the one place a wave is listed:
# _targets.R maps over crdc_waves(), and every per-year list in the pipeline is
# derived from that map rather than written out by hand.

#' The most recent CRDC wave. It selects the recent-year model sample, and it is
#' the YEAR stamped on draws from models fit without a YEAR term (m1/m2).
RECENT_YEAR <- "23-24"

#' Per-year objects written to export/stages/crdc/, one parquet per object and
#' wave. Shared by the stage_crdc target and scripts/build_stages_local.R so
#' the two cannot drift apart.
CRDC_STAGE_OBJECTS <- c("full_crdc_data", "model_data", "popcounts", "schenrollraw",
                        "lerefs", "ccd_sch_geo", "ccd_dist_geo")

#' Target names of the staged per-year objects, e.g. "model_data_y2324".
crdc_stage_names <- function(waves = crdc_waves()) {
  as.vector(outer(waves$target_name, CRDC_STAGE_OBJECTS,
                  function(y, o) paste(o, y, sep = "_")))
}

#' National totals validate_le() asserts on each wave's fullref_data: schools,
#' and students arrested and referred, summed over reporting cells. Measured on
#' 2026-09-29 (#10), after #9 made every reserve code but -9 missing.
#' - 2023-24 matches OCR's 33,910 students arrested.
#' - 2021-22 arrests are 34,844 against OCR's 34,846, and referrals 209,343
#'   against the 209,353 this pipeline asserted before #9. A race-by-sex count
#'   is the with-IDEA cell plus the without-disabilities cell, so it has no
#'   known total where either is missing; 2 arrests and 10 referrals sit beside
#'   a missing sibling cell.
#' - 2017-18 referrals are 221,301 against the earlier 221,303, for the same
#'   reason (2 referrals).
#' A change that moves one of these needs a reason written here.
CRDC_NATIONAL_TOTALS <- tibble::tribble(
  ~year,   ~schools, ~arrests, ~referrals,
  "23-24",    97094,    33910,     195932,
  "21-22",    98010,    34844,     209343,
  "17-18",    97632,    52300,     221301,
  "15-16",    96360,    62020,     234959
)

#' Waves whose Appendix Workbook carries the Appendix K COMBOKEY -> NCES
#' crosswalk (R/crosswalk.R). Earlier waves reuse the latest one.
CRDC_CROSSWALK_WAVES <- c("2023-24", "2021-22")

#' One row per CRDC wave, newest first.
#'
#' @param dest_dir root the raw CSVs are extracted under (default "tmp/data").
#' @return tibble: year ("23-24"), year_full ("2023-24"), target_name ("y2324"),
#'   ccd_year (the CCD fall year, 2023), enrollment_path, le_path, and
#'   workbook_path (the Appendix Workbook; NA for waves without a crosswalk).
crdc_waves <- function(dest_dir = "tmp/data") {
  waves <- tibble::tibble(
    year      = c("23-24", "21-22", "17-18", "15-16"),
    year_full = c("2023-24", "2021-22", "2017-18", "2015-16"),
    ccd_year  = c(2023, 2021, 2017, 2015)
  )
  waves$target_name <- paste0("y", gsub("-", "", waves$year, fixed = TRUE))
  paths <- lapply(waves$year_full, crdc_expected_paths, dest_dir = dest_dir)
  waves$enrollment_path <- vapply(paths, `[[`, character(1), "enrollment_path")
  waves$le_path <- vapply(paths, `[[`, character(1), "le_path")
  waves$workbook_path <- ifelse(
    waves$year_full %in% CRDC_CROSSWALK_WAVES,
    file.path(dest_dir, CRDC_WAVE_DIRS[waves$year_full],
              paste(waves$year_full, "Appendix Workbook.xlsx")),
    NA_character_)
  waves
}
