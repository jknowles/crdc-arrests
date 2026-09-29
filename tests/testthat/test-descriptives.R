# The annual and model descriptives templates roll staged school rows up to
# LEAs and totals (#10). After #9 a school row's ARRESTS or REFERRALS can be NA,
# and school-level stu_enroll still counts every student, so counts sum the
# reporting cells and rates divide by the reporting enrollment.

# Two LEAs. L1: s1 reports, s2 is missing both counts. L2: s3 is missing both.
descriptives_fixture <- function() {
  data.frame(
    YEAR = "23-24", LEA_STATE = "AL",
    LEAID = c("L1", "L1", "L2"),
    COMBOKEY = c("s1", "s2", "s3"),
    RACE = "TOTAL", SEX = "TOTAL",
    ARRESTS = c(4, NA, NA),
    REFERRALS = c(8, NA, NA),
    stu_enroll = c(1000, 500, 200),
    arr_enroll = c(1000, 0, 0),
    ref_enroll = c(1000, 0, 0),
    JJ = c("No", "Yes", "No"),
    stringsAsFactors = FALSE)
}

test_that("descriptives_lea sums reporting schools over their own enrollment", {
  suppressPackageStartupMessages(library(dplyr))
  out <- descriptives_lea(descriptives_fixture())
  l1 <- out[out$LEAID == "L1", ]
  expect_equal(l1$ARRESTS, 4)
  expect_equal(l1$stu_enroll, 1500)   # every student
  expect_equal(l1$arr_enroll, 1000)   # students in reporting schools
  expect_equal(l1$arrest_rate, 4)     # 4 per 1,000, not 4 per 1,500
  expect_equal(l1$referral_rate, 8)
  expect_equal(l1$jj_count, 1)
  # An LEA with nothing reported has no count and no rate.
  l2 <- out[out$LEAID == "L2", ]
  expect_true(is.na(l2$ARRESTS))
  expect_true(is.na(l2$arrest_rate))
})

test_that("descriptives_totals skips missing LEAs instead of returning NA", {
  suppressPackageStartupMessages(library(dplyr))
  tot <- descriptives_totals(ungroup(descriptives_lea(descriptives_fixture())))
  expect_equal(tot$all_lea_count, 2)
  expect_equal(tot$lea_any_arr, 1)
  expect_equal(tot$enrollment, 1700)
  expect_equal(tot$arrests, 4)
  expect_equal(tot$referrals, 8)
  expect_equal(tot$arrest_rate, 4)
  expect_equal(tot$referral_rate, 8)
  expect_equal(tot$arrest_nnh, 250)
})

test_that("descriptives_totals keeps the caller's grouping", {
  suppressPackageStartupMessages(library(dplyr))
  sch <- descriptives_fixture()
  sch$LEA_STATE[3] <- "AK"
  tot <- descriptives_lea(sch) |> ungroup() |> group_by(LEA_STATE) |>
    descriptives_totals()
  expect_equal(nrow(tot), 2)
  # A state with nothing reported has no count and no rate, not zero.
  expect_true(is.na(tot$arrests[tot$LEA_STATE == "AK"]))
  expect_true(is.na(tot$arrest_rate[tot$LEA_STATE == "AK"]))
  expect_equal(tot$arrests[tot$LEA_STATE == "AL"], 4)
})
