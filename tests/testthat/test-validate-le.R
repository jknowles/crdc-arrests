# validate_le() checks the long school file, fullref_data, before it feeds the
# model data (#10). It must stop the pipeline, naming the failed check, rather
# than evaluate checks and discard them.

# Two schools: E reports 2 arrests and has one missing (-3) cell; A is all -5.
validate_fixture <- function() {
  suppressPackageStartupMessages({library(dplyr); library(tidyr)})
  sch_ref <- rbind(
    le_school("E", cells = list(SCH_DISCWODIS_ARR_BL_M = -3, SCH_DISCWODIS_ARR_WH_M = 2,
                                SCH_DISCWODIS_REF_WH_F = 4),
              instances = c(ARR_WODIS = 2, ARR_IDEA = 0, REF_WODIS = 4, REF_IDEA = 0)),
    le_school("A", fill = -5))
  enroll <- expand.grid(COMBOKEY = c("E", "A"), RACE = c("WH", "BL"), SEX = c("M", "F"),
                        stringsAsFactors = FALSE)
  enroll$stu_enroll <- 10
  combo <- inner_join(suppressMessages(reshape_le(sch_ref, year = "23-24")), enroll,
                      by = c("COMBOKEY", "RACE", "SEX"))
  suppressMessages(reshape_le_rate_long(combo, year = "23-24"))
}

fixture_totals <- function(year = "23-24", schools = 2, arrests = 2, referrals = 4) {
  tibble::tibble(year = year, schools = schools, arrests = arrests,
                 referrals = referrals)
}

# Replace one column's value in the rows that match.
tamper <- function(x, combokey, race, sex, col, value) {
  x <- dplyr::ungroup(x)
  hit <- x$COMBOKEY == combokey & x$RACE == race & x$SEX == sex
  x[[col]][hit] <- value
  x
}

test_that("validate_le passes a file that adds up and matches the recorded totals", {
  expect_true(validate_le(validate_fixture(), year = "23-24",
                          expected = fixture_totals()))
})

test_that("validate_le stops when a national total moves", {
  x <- validate_fixture()
  expect_error(validate_le(x, year = "23-24", expected = fixture_totals(arrests = 3)),
               "national_totals")
  expect_error(validate_le(x, year = "23-24", expected = fixture_totals(referrals = 5)),
               "national_totals")
  expect_error(validate_le(x, year = "23-24", expected = fixture_totals(schools = 3)),
               "national_totals")
})

test_that("validate_le stops for a wave with no recorded totals", {
  expect_error(validate_le(validate_fixture(), year = "23-24",
                           expected = fixture_totals(year = "21-22")),
               "no national totals")
})

test_that("validate_le stops when a school is missing a subgroup row", {
  x <- dplyr::ungroup(validate_fixture())
  x <- x[!(x$COMBOKEY == "E" & x$RACE == "BL" & x$SEX == "F"), ]
  expect_error(validate_le(x, year = "23-24", expected = fixture_totals()), "balanced")
})

test_that("validate_le stops when a school total does not add up", {
  x <- tamper(validate_fixture(), "E", "TOTAL", "TOTAL", "ARRESTS", 5)
  expect_error(validate_le(x, year = "23-24", expected = fixture_totals()),
               "totals_add_up")
})

test_that("validate_le stops when a school's total columns disagree with its total row", {
  x <- tamper(validate_fixture(), "E", "WH", "M", "total_arrests", 7)
  expect_error(validate_le(x, year = "23-24", expected = fixture_totals()),
               "school_total_columns")
})

test_that("validate_le stops when a missing cell keeps its enrollment in the denominator", {
  x <- tamper(validate_fixture(), "E", "BL", "M", "arr_enroll", 10)
  expect_error(validate_le(x, year = "23-24", expected = fixture_totals()),
               "missing_not_counted")
})
