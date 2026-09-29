# Reserve codes in the arrest and referral cells (#9).
#
# Only -9 (not applicable / skipped) is a structural zero. Every other reserve
# code is missing: the cell drops out of both the count and the enrollment it is
# divided by, and an LEA subgroup with no reporting cell is dropped from the
# models. In 2023-24 a -3 (skip-logic failure) cell is zero when the school
# reports zero arrest instances for that disability group, because OCR's
# validation rules ARRS_RC4/RC5 require arrested students to be zero there.

le_cell_names <- function() {
  g <- expand.grid(RACE = c("WH", "BL"), SEX = c("M", "F"), TYPE = c("ARR", "REF"),
                   DISAB = c("WODIS", "WDIS"), stringsAsFactors = FALSE)
  ifelse(g$DISAB == "WDIS",
         sprintf("SCH_DISCWDIS_%s_IDEA_%s_%s", g$TYPE, g$RACE, g$SEX),
         sprintf("SCH_DISCWODIS_%s_%s_%s", g$TYPE, g$RACE, g$SEX))
}

# One school's row of the Referrals and Arrests file. `cells` overrides named
# cells; `instances` sets the ARRS-1/ARRS-4 instance counts, or drops them
# (NULL), as in waves whose public file carries none.
le_school <- function(combokey, fill = 0, cells = list(),
                      instances = c(ARR_WODIS = 0, ARR_IDEA = 0,
                                    REF_WODIS = 0, REF_IDEA = 0)) {
  row <- data.frame(COMBOKEY = combokey, stringsAsFactors = FALSE)
  for (nm in names(instances)) {
    parts <- strsplit(nm, "_")[[1]]
    row[[sprintf("SCH_%sINSTANCES_%s", parts[1], parts[2])]] <- instances[[nm]]
  }
  for (nm in le_cell_names()) row[[nm]] <- fill
  for (nm in names(cells)) row[[nm]] <- cells[[nm]]
  row
}

cell_value <- function(out, combokey, race, sex, col = "ARRESTS") {
  out[[col]][out$COMBOKEY == combokey & out$RACE == race & out$SEX == sex]
}

test_that("crdc_le_value reads -9 as zero and every other reserve code as missing", {
  expect_equal(crdc_le_value(c(3, 0, -9, -3, -5, -6, -10, -11, -12, -13)),
               c(3, 0, 0, NA, NA, NA, NA, NA, NA, NA))
})

test_that("crdc_le_value reads -3 as zero only where the school reports zero instances", {
  expect_equal(crdc_le_value(rep(-3, 5), instances = c(0, -9, 2, -5, NA)),
               c(0, 0, NA, NA, NA))
  # Instances never turn any other code into a zero.
  expect_equal(crdc_le_value(c(-5, -6), instances = c(0, 0)), c(NA_real_, NA_real_))
})

test_that("reshape_le keeps action-plan and force-certified schools missing, not zero", {
  suppressPackageStartupMessages({library(dplyr); library(tidyr)})
  sch_ref <- rbind(le_school("A", fill = -5), le_school("B", fill = -6),
                   le_school("C", fill = -9))
  out <- suppressMessages(reshape_le(sch_ref, year = "23-24"))
  expect_true(all(is.na(out$ARRESTS[out$COMBOKEY %in% c("A", "B")])))
  expect_true(all(is.na(out$REFERRALS[out$COMBOKEY %in% c("A", "B")])))
  expect_true(all(out$ARRESTS[out$COMBOKEY == "C"] == 0))
  expect_true(all(out$REFERRALS[out$COMBOKEY == "C"] == 0))
})

test_that("reshape_le resolves -3 from the instance count of its own disability group", {
  suppressPackageStartupMessages({library(dplyr); library(tidyr)})
  sch_ref <- rbind(
    # zero instances without disabilities: the -3 cell is zero
    le_school("D", cells = list(SCH_DISCWODIS_ARR_BL_M = -3)),
    # two instances without disabilities: the -3 cell is unknown
    le_school("E", cells = list(SCH_DISCWODIS_ARR_BL_M = -3, SCH_DISCWODIS_ARR_WH_M = 2),
              instances = c(ARR_WODIS = 2, ARR_IDEA = 0, REF_WODIS = 2, REF_IDEA = 0)),
    # zero IDEA instances resolve an IDEA cell, whatever the other group reports
    le_school("F", cells = list(SCH_DISCWDIS_ARR_IDEA_BL_M = -3, SCH_DISCWODIS_ARR_WH_M = 3),
              instances = c(ARR_WODIS = 3, ARR_IDEA = -9, REF_WODIS = 3, REF_IDEA = 0)))
  out <- suppressMessages(reshape_le(sch_ref, year = "23-24"))
  expect_equal(cell_value(out, "D", "BL", "M"), 0)
  expect_true(is.na(cell_value(out, "E", "BL", "M")))
  expect_equal(cell_value(out, "E", "WH", "M"), 2)
  expect_equal(cell_value(out, "E", "BL", "M", "REFERRALS"), 0)
  expect_equal(cell_value(out, "F", "BL", "M"), 0)
  expect_equal(cell_value(out, "F", "WH", "M"), 3)
})

test_that("reshape_le leaves -3 missing in a wave with no instance counts", {
  suppressPackageStartupMessages({library(dplyr); library(tidyr)})
  sch_ref <- le_school("G", cells = list(SCH_DISCWODIS_ARR_BL_M = -3), instances = NULL)
  out <- suppressMessages(reshape_le(sch_ref, year = "21-22"))
  expect_true(is.na(cell_value(out, "G", "BL", "M")))
  expect_equal(cell_value(out, "G", "WH", "M"), 0)
})

test_that("reshape_le_rate_long totals only the reporting cells, over their own enrollment", {
  suppressPackageStartupMessages({library(dplyr); library(tidyr)})
  sch_ref <- rbind(
    le_school("E", cells = list(SCH_DISCWODIS_ARR_BL_M = -3, SCH_DISCWODIS_ARR_WH_M = 2),
              instances = c(ARR_WODIS = 2, ARR_IDEA = 0, REF_WODIS = 2, REF_IDEA = 0)),
    le_school("A", fill = -5))
  enroll <- expand.grid(COMBOKEY = c("E", "A"), RACE = c("WH", "BL"), SEX = c("M", "F"),
                        stringsAsFactors = FALSE)
  enroll$stu_enroll <- 10
  combo <- inner_join(suppressMessages(reshape_le(sch_ref, year = "23-24")), enroll,
                      by = c("COMBOKEY", "RACE", "SEX"))
  out <- suppressMessages(reshape_le_rate_long(combo, year = "23-24"))

  # The missing cell keeps its enrollment but reports none of it.
  expect_true(is.na(cell_value(out, "E", "BL", "M")))
  expect_equal(cell_value(out, "E", "BL", "M", "stu_enroll"), 10)
  expect_equal(cell_value(out, "E", "BL", "M", "arr_enroll"), 0)
  expect_true(is.na(cell_value(out, "E", "BL", "M", "arrest_rate")))
  expect_equal(cell_value(out, "E", "BL", "M", "ref_enroll"), 10)

  # Male total: WH_M reports 2 arrests over 10 students; BL_M is left out.
  expect_equal(cell_value(out, "E", "TOTAL", "M"), 2)
  expect_equal(cell_value(out, "E", "TOTAL", "M", "stu_enroll"), 20)
  expect_equal(cell_value(out, "E", "TOTAL", "M", "arr_enroll"), 10)
  expect_equal(cell_value(out, "E", "TOTAL", "M", "arrest_rate"), 200)
  expect_equal(cell_value(out, "E", "TOTAL", "M", "ref_enroll"), 20)

  # A school with nothing reported has no total, not a zero.
  expect_true(is.na(cell_value(out, "A", "TOTAL", "TOTAL")))
  expect_equal(cell_value(out, "A", "TOTAL", "TOTAL", "arr_enroll"), 0)
  expect_true(all(is.na(out$total_arrests[out$COMBOKEY == "A"])))
})

test_that("reshape_le_rate_long leaves a positive count with no known enrollment missing", {
  suppressPackageStartupMessages({library(dplyr); library(tidyr)})
  sch_ref <- le_school("H", cells = list(SCH_DISCWODIS_ARR_BL_M = 1,
                                         SCH_DISCWODIS_ARR_WH_M = 2))
  enroll <- expand.grid(COMBOKEY = "H", RACE = c("WH", "BL"), SEX = c("M", "F"),
                        stringsAsFactors = FALSE)
  enroll$stu_enroll <- ifelse(enroll$RACE == "BL" & enroll$SEX == "M", NA, 10)
  combo <- inner_join(suppressMessages(reshape_le(sch_ref, year = "23-24")), enroll,
                      by = c("COMBOKEY", "RACE", "SEX"))
  out <- suppressMessages(reshape_le_rate_long(combo, year = "23-24"))
  expect_true(is.na(cell_value(out, "H", "BL", "M")))
  # A zero over enrollment coded -9 is a zero over zero students, as before.
  expect_equal(cell_value(out, "H", "BL", "M", "REFERRALS"), 0)
  expect_equal(cell_value(out, "H", "TOTAL", "M"), 2)
  expect_equal(cell_value(out, "H", "TOTAL", "M", "arr_enroll"), 10)
})

# School-level model data for three LEAs, one subgroup each.
collapse_fixture <- function() {
  data.frame(
    YEAR = "23-24", LEA_STATE = "AL",
    LEAID = c("0100001", "0100001", "0100002", "0100003"),
    LEA_NAME = c("One", "One", "Two", "Three"),
    COMBOKEY = c("s1", "s2", "s3", "s4"),
    RACE = "BL", SEX = "M",
    ARRESTS = c(3, NA, NA, 1),
    REFERRALS = c(5, NA, NA, NA),
    stu_enroll = c(100, 50, 80, 60),
    arr_enroll = c(100, 0, 0, 60),
    ref_enroll = c(100, 0, 0, 0),
    highest_grade_offered = 12,
    stringsAsFactors = FALSE)
}

test_that("crdc_lea_collapse sums reporting cells and records the reporting share", {
  suppressPackageStartupMessages(library(dplyr))
  out <- as.data.frame(crdc_lea_collapse(collapse_fixture()))
  one <- out[out$LEAID == "0100001", ]
  expect_equal(one$ARRESTS, 3)
  expect_equal(one$stu_enroll, 100)       # arrest-reporting enrollment: the model's trials
  expect_equal(one$enroll_all, 150)
  expect_equal(one$share_enroll_reported, 100 / 150)
  expect_equal(one$arrest_rate, 30)
  expect_equal(one$referral_rate, 50)

  two <- out[out$LEAID == "0100002", ]
  expect_true(is.na(two$ARRESTS))
  expect_equal(two$stu_enroll, 0)
  expect_equal(two$share_enroll_reported, 0)

  three <- out[out$LEAID == "0100003", ]
  expect_equal(three$ARRESTS, 1)
  expect_true(is.na(three$REFERRALS))
  expect_true(is.na(three$referral_rate))
  expect_true(is.na(three$total_referrals))
})

test_that("crdc_lea_collapse gives no total_referrals to an LEA with any referral cell missing", {
  suppressPackageStartupMessages(library(dplyr))
  d <- data.frame(
    YEAR = "23-24", LEA_STATE = "AL",
    LEAID = c("0100004", "0100004", "0100005", "0100005"),
    LEA_NAME = c("Four", "Four", "Five", "Five"),
    COMBOKEY = c("s5", "s5", "s6", "s6"),
    RACE = c("BL", "WH", "BL", "WH"), SEX = "M",
    ARRESTS = c(1, 2, 1, 2), REFERRALS = c(4, NA, 4, 6),
    stu_enroll = 100, arr_enroll = 100, ref_enroll = c(100, 0, 100, 100),
    highest_grade_offered = 12, stringsAsFactors = FALSE)
  out <- as.data.frame(crdc_lea_collapse(d))
  # A partial count is not comparable with a whole LEA's, so it is left out.
  expect_true(all(is.na(out$total_referrals[out$LEAID == "0100004"])))
  expect_equal(out$referral_rate[out$LEAID == "0100004" & out$RACE == "BL"], 40)
  expect_true(all(out$total_referrals[out$LEAID == "0100005"] == 10))
})

test_that("restrict_model_data keeps arrests with missing referrals and drops missing arrests", {
  suppressPackageStartupMessages(library(dplyr))
  lea <- crdc_lea_collapse(collapse_fixture())
  out <- restrict_model_data(lea, enrollment_cap = 30)$data
  expect_setequal(out$LEAID, c("0100001", "0100003"))
  expect_true(is.na(out$referral_rate[out$LEAID == "0100003"]))
})

test_that("referral_model_data drops rows missing the covariates a model uses", {
  d <- data.frame(LEAID = c("a", "b", "c"), referral_rate = c(1, NA, 2),
                  total_referrals = c(3, 4, NA))
  # m2 and m4 use referral_rate only
  expect_equal(suppressMessages(referral_model_data(d))$LEAID, c("a", "c"))
  # m5 also uses total_referrals
  expect_equal(suppressMessages(referral_model_data(
    d, covariates = c("referral_rate", "total_referrals")))$LEAID, "a")
})
