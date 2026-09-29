# The 2023-24 CRDC wave (#7): wave registry, ingest, reserve codes, LEA names.

# --- wave registry -----------------------------------------------------------

test_that("crdc_waves() lists 2023-24 with its CCD year and canonical paths", {
  w <- crdc_waves()
  expect_true("23-24" %in% w$year)
  row <- w[w$year == "23-24", ]
  expect_equal(row$year_full, "2023-24")
  expect_equal(row$target_name, "y2324")
  expect_equal(row$ccd_year, 2023)
  for (i in seq_len(nrow(w))) {
    exp <- crdc_expected_paths(w$year_full[i], dest_dir = "tmp/data")
    expect_equal(w$enrollment_path[i], exp$enrollment_path, info = w$year[i])
    expect_equal(w$le_path[i], exp$le_path, info = w$year[i])
  }
})

test_that("RECENT_YEAR is a listed wave and the most recent one", {
  w <- crdc_waves()
  expect_true(RECENT_YEAR %in% w$year)
  expect_equal(RECENT_YEAR, max(w$year))
})

test_that("draw processing requires the recent year rather than defaulting it", {
  # postprocess.R attaches the modeling stack, so read its definitions without
  # sourcing it: a default here is how m1/m2 draws got stamped with a stale year.
  exprs <- parse(file.path("..", "..", "R", "postprocess.R"))
  fn_formals <- function(name) {
    for (e in exprs) {
      if (is.call(e) && identical(e[[1]], as.name("<-")) &&
          identical(e[[2]], as.name(name))) {
        return(e[[3]][[2]])  # the formals pairlist of `function(...)`
      }
    }
    stop("function not found: ", name)
  }
  no_default <- function(f, arg) arg %in% names(f) && identical(f[[arg]], quote(expr = ))
  expect_true(no_default(fn_formals("process_all_targets"), "recent_year"))
  expect_true(no_default(fn_formals("process_target_draws"), "recent_year"))
  expect_true(no_default(fn_formals("process_single_model_draws"), "default_year"))
})

# --- ingest ------------------------------------------------------------------

write_csv_lines <- function(lines) {
  path <- tempfile(fileext = ".csv")
  writeLines(lines, path)
  path
}

test_that("read_crdc_csv keeps IDs as zero-padded character", {
  path <- write_csv_lines(c(
    'LEA_STATE,LEAID,SCHID,COMBOKEY,SCH_JUST,SCH_ENR_BL_M',
    '"AL","0100002","01705","010000201705","Yes",4'))
  d <- read_crdc_csv(path)
  expect_identical(d$LEAID, "0100002")
  expect_identical(d$SCHID, "01705")
  expect_identical(d$COMBOKEY, "010000201705")
  expect_true(is.numeric(d$SCH_ENR_BL_M))
})

test_that("read_crdc_csv maps the 2023-24 SCH_JUST flag to JJ", {
  path <- write_csv_lines(c(
    'LEAID,SCHID,COMBOKEY,SCH_JUST',
    '"0100002","01705","010000201705","Yes"'))
  d <- read_crdc_csv(path)
  expect_true("JJ" %in% names(d))
  expect_false("SCH_JUST" %in% names(d))
  expect_identical(d$JJ, "Yes")
})

test_that("read_crdc_csv leaves an older file with JJ unchanged", {
  path <- write_csv_lines(c(
    'LEAID,SCHID,COMBOKEY,JJ',
    '"0100002","01705","010000201705","No"'))
  expect_identical(read_crdc_csv(path)$JJ, "No")
})

# --- reserve codes -----------------------------------------------------------

test_that("crdc_sub treats -10 (suppressed under EO 14168) as missing", {
  expect_true(is.na(crdc_sub(-10)))
})

test_that("the 2023-24 reserve-code dictionary follows the 2023-24 manual", {
  f <- crdc_missing_code_for("23-24")
  expect_equal(f(c(-3, -5, -6, -7, -9, -10, -11, -13, 4)),
               c("Processing Error", "Action Plan", "Force Certified",
                 "Data are Indeterminable", "Not Applicable / Skipped",
                 "Suppressed (EO 14168)", "Suppressed for Data Quality",
                 "Missing DIND skip logic", "Not Missing"))
})

test_that("crdc_missing_code_for fails on a wave it has no dictionary for", {
  expect_error(crdc_missing_code_for("99-00"), "reserve-code dictionary")
})

enroll_2324_fixture <- function() {
  data.frame(
    LEA_STATE = "AL", LEAID = "0100002", SCHID = c("01705", "01706"),
    COMBOKEY = c("010000201705", "010000201706"), JJ = "No",
    SCH_ENR_BL_M = c(10, -11), SCH_ENR_BL_F = c(12, 3), SCH_ENR_BL_X = c(-10, -10),
    TOT_ENR_M = c(10, 0), SCH_ELPROGENR_IDEA_M = c(1, 1),
    stringsAsFactors = FALSE)
}

test_that("incomplete_enrollments uses the 2023-24 dictionary and ignores X cells", {
  skip_if_not_installed("tidyr")
  suppressPackageStartupMessages(library(dplyr))
  out <- incomplete_enrollments(enroll_2324_fixture(), year = "23-24")
  expect_equal(nrow(out), 1)
  expect_equal(out$RESERVE_CODE, "Suppressed for Data Quality")
  expect_false("X" %in% out$SEX)
})

test_that("sch_denom_enroll on 2023-24 keeps only race-by-sex counts", {
  skip_if_not_installed("tidyr")
  suppressPackageStartupMessages(library(dplyr))
  out <- suppressMessages(sch_denom_enroll(enroll_2324_fixture(), year = "23-24"))
  expect_setequal(names(out), c("COMBOKEY", "RACE", "SEX", "stu_enroll"))
  expect_false("X" %in% out$SEX)
})

le_2324_fixture <- function() {
  # School 1 reported zero arrest instances, so OCR's autofill wrote -9 into
  # its per-student cells. School 2 reported two arrested Black male students.
  # Nonbinary (_X) cells are -10 nationally in 2023-24.
  cells <- function(ref, arr) c(ref, arr)
  data.frame(
    LEA_STATE = "AL", LEAID = "0100002", SCHID = c("01705", "01706"),
    COMBOKEY = c("010000201705", "010000201706"), JJ = "No",
    SCH_REFINSTANCES_WODIS = c(1, 3), SCH_ARRINSTANCES_WODIS = c(0, 2),
    SCH_DISCWODIS_REF_BL_M = c(1, 2), SCH_DISCWODIS_REF_BL_F = c(0, 1),
    SCH_DISCWODIS_REF_BL_X = c(-10, -10),
    SCH_DISCWODIS_ARR_BL_M = c(-9, 2), SCH_DISCWODIS_ARR_BL_F = c(-9, 0),
    SCH_DISCWODIS_ARR_BL_X = c(-10, -10),
    SCH_DISCWDIS_REF_IDEA_BL_M = c(0, 0), SCH_DISCWDIS_REF_IDEA_BL_F = c(0, 0),
    SCH_DISCWDIS_REF_IDEA_BL_X = c(-10, -10),
    SCH_DISCWDIS_ARR_IDEA_BL_M = c(-9, 0), SCH_DISCWDIS_ARR_IDEA_BL_F = c(-9, 0),
    SCH_DISCWDIS_ARR_IDEA_BL_X = c(-10, -10),
    TOT_DISCWODIS_ARR_M = c(-9, 2),
    stringsAsFactors = FALSE)
}

test_that("reshape_le reads 2023-24 skipped arrest cells as zero, never negative", {
  skip_if_not_installed("tidyr")
  suppressPackageStartupMessages({library(dplyr); library(tidyr)})
  out <- suppressMessages(reshape_le(le_2324_fixture(), year = "23-24"))
  expect_true(all(out$ARRESTS >= 0))
  expect_true(all(out$REFERRALS >= 0))
  s1 <- out[out$COMBOKEY == "010000201705" & out$SEX %in% c("M", "F"), ]
  expect_equal(sum(s1$ARRESTS), 0)
  s2m <- out[out$COMBOKEY == "010000201706" & out$SEX == "M", ]
  expect_equal(s2m$ARRESTS, 2)
})

# --- LEA names -----------------------------------------------------------------

test_that("canonical_lea_names takes each LEA's name from its latest wave", {
  suppressPackageStartupMessages(library(dplyr))
  d <- data.frame(
    LEAID    = c("A", "A", "A", "B", "C"),
    LEA_NAME = c("Old A", "Mid A", "New A", "Only 23-24 B", "Only 15-16 C"),
    YEAR     = c("15-16", "21-22", "23-24", "23-24", "15-16"),
    stringsAsFactors = FALSE)
  out <- canonical_lea_names(d)
  got <- stats::setNames(out$last_name, out$LEAID)
  expect_equal(got[["A"]], "New A")
  expect_equal(got[["B"]], "Only 23-24 B")
  expect_equal(got[["C"]], "Only 15-16 C")
  expect_equal(nrow(out), 3)
})
