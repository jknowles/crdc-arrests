# NYC and the Appendix K crosswalk (#8).
#
# CRDC files New York City as one LEA (3620580). CCD lists the same schools under
# ~32 geographic-district LEAIDs with different NCES school IDs, so a direct
# COMBOKEY = ncessch join drops every NYC school. OCR's Appendix K crosswalk
# maps each COMBOKEY to its NCES school ID.

xw_fixture <- function() {
  rbind(
    data.frame(COMBOKEY = c("362058000116", "010000200870"),
               ncessch  = c("360007700116", "010000200870"),
               match_step = "Primary Key", source_year = "2021-22"),
    data.frame(COMBOKEY = c("362058000116", "362058000127"),
               ncessch  = c("360007700999", "360008700127"),
               match_step = "Modified Primary Key", source_year = "2023-24"))
}

test_that("crosswalk_for_wave prefers the wave's own crosswalk, then the latest", {
  xw <- xw_fixture()
  own <- crosswalk_for_wave(xw, "2021-22")
  expect_equal(own$ncessch[own$COMBOKEY == "362058000116"], "360007700116")
  latest <- crosswalk_for_wave(xw, "2017-18")
  expect_equal(latest$ncessch[latest$COMBOKEY == "362058000116"], "360007700999")
  expect_true("362058000127" %in% latest$COMBOKEY)
  expect_false(anyDuplicated(latest$COMBOKEY) > 0)
})

test_that("build_crosswalk drops unmatched rows and keeps 12-character IDs", {
  a <- data.frame(COMBOKEY = c("362058000116", "090000100001"),
                  ncessch = c("360007700116", NA),
                  match_step = c("Modified Primary Key", "Unmatched"),
                  source_year = "2023-24")
  out <- build_crosswalk(list(a))
  expect_equal(out$COMBOKEY, "362058000116")
  expect_true(all(nchar(out$ncessch) == 12))
})

crdc_fixture <- function() {
  # One NYC school, one ordinary school, one school CCD does not have.
  data.frame(
    YEAR = "23-24",
    COMBOKEY = c("362058000116", "010000200870", "010000299999"),
    LEAID = c("3620580", "0100002", "0100002"),
    LEA_NAME = c("NEW YORK CITY PUBLIC SCHOOLS", "Albertville City", "Albertville City"),
    ARRESTS = c(1, 2, 3),
    stringsAsFactors = FALSE)
}

ccd_fixture <- function() {
  data.frame(
    ncessch_num = c(360007700116, 10000200870),
    leaid = c(3600077, 100002),
    lea_name = c("NEW YORK CITY GEOGRAPHIC DISTRICT # 2", "Albertville City"),
    highest_grade_offered = c(12, 8), lowest_grade_offered = c(9, 6),
    latitude = c(40.7, 34.3), longitude = c(-74, -86.2), enrollment = c(500, 700))
}

test_that("intersect_crdc_ccd joins NYC schools through the crosswalk", {
  suppressPackageStartupMessages(library(dplyr))
  xw <- data.frame(COMBOKEY = "362058000116", ncessch = "360007700116")
  out <- suppressMessages(intersect_crdc_ccd(crdc_fixture(), ccd_fixture(), crosswalk = xw))
  expect_setequal(out$COMBOKEY, c("362058000116", "010000200870"))
  nyc <- out[out$COMBOKEY == "362058000116", ]
  expect_equal(nyc$LEAID, "3600077")
  expect_equal(nyc$crdc_leaid, "3620580")
  expect_equal(nyc$LEA_NAME, "NEW YORK CITY GEOGRAPHIC DISTRICT # 2")
  expect_equal(nyc$highest_grade_offered, 12)
  other <- out[out$COMBOKEY == "010000200870", ]
  expect_equal(other$LEAID, "0100002")
  expect_equal(other$LEA_NAME, "Albertville City")
})

test_that("without a crosswalk entry NYC schools do not match, as before", {
  suppressPackageStartupMessages(library(dplyr))
  xw <- data.frame(COMBOKEY = character(0), ncessch = character(0))
  out <- suppressMessages(intersect_crdc_ccd(crdc_fixture(), ccd_fixture(), crosswalk = xw))
  expect_equal(out$COMBOKEY, "010000200870")
})

test_that("crosswalk_match_summary counts direct, recovered and unmatched schools", {
  suppressPackageStartupMessages(library(dplyr))
  xw <- data.frame(COMBOKEY = "362058000116", ncessch = "360007700116")
  s <- crosswalk_match_summary(crdc_fixture(), ccd_fixture(), xw)
  expect_equal(s$schools, 3)
  expect_equal(s$matched_direct, 1)
  expect_equal(s$recovered_by_crosswalk, 1)
  expect_equal(s$unmatched, 1)
  expect_equal(s$nyc_schools, 1)
  expect_equal(s$nyc_matched, 1)
})

test_that("lea_parents maps each NYC geographic district to the CRDC LEA", {
  suppressPackageStartupMessages(library(dplyr))
  md <- data.frame(
    LEAID = c("3600077", "3600077", "3600087", "0100002"),
    crdc_leaid = c("3620580", "3620580", "3620580", "0100002"),
    crdc_lea_name = c(rep("NEW YORK CITY PUBLIC SCHOOLS", 3), "Albertville City"))
  p <- lea_parents(md)
  expect_setequal(p$LEAID, c("3600077", "3600087"))
  expect_true(all(p$parent_leaid == "3620580"))
  expect_true(all(p$parent_name == "NEW YORK CITY PUBLIC SCHOOLS"))
})

test_that("add_lea_parents marks the NYC districts and the citywide aggregate", {
  dim <- data.frame(
    LEAID = c("3600077", "3600087", "3620580", "0100002"),
    lea_name = c("GEO DISTRICT 2", "GEO DISTRICT 12", "NYC CHANCELLOR'S OFFICE", "Albertville City"),
    LEA_STATE = c("NY", "NY", "NY", "AL"), state_name = c(rep("New York", 3), "Alabama"),
    lat = c(40.7, 40.8, 40.71, 34.3), lon = c(-74, -73.9, -74.0, -86.2),
    enrollment = c(500L, 300L, NA, 700L))
  parents <- data.frame(LEAID = c("3600077", "3600087"), parent_leaid = "3620580",
                        parent_name = "NEW YORK CITY PUBLIC SCHOOLS")
  out <- add_lea_parents(dim, parents)
  expect_equal(out$parent_leaid[out$LEAID == "3600077"], "3620580")
  expect_true(is.na(out$parent_leaid[out$LEAID == "0100002"]))
  agg <- out[out$LEAID == "3620580", ]
  expect_true(agg$is_aggregate)
  expect_equal(agg$lea_name, "NEW YORK CITY PUBLIC SCHOOLS")
  expect_equal(agg$enrollment, 800L)
  expect_false(any(out$is_aggregate[out$LEAID != "3620580"]))
  expect_equal(nrow(out), 4)
})

test_that("add_lea_parents creates the aggregate row when CCD lacks it", {
  dim <- data.frame(LEAID = "3600077", lea_name = "GEO DISTRICT 2", LEA_STATE = "NY",
                    state_name = "New York", lat = 40.7, lon = -74, enrollment = 500L)
  parents <- data.frame(LEAID = "3600077", parent_leaid = "3620580",
                        parent_name = "NEW YORK CITY PUBLIC SCHOOLS")
  out <- add_lea_parents(dim, parents)
  expect_equal(nrow(out), 2)
  agg <- out[out$LEAID == "3620580", ]
  expect_true(agg$is_aggregate)
  expect_equal(agg$LEA_STATE, "NY")
  expect_equal(agg$enrollment, 500L)
})

vendored_csv <- function() file.path("..", "..", "data", "crdc_ncessch_crosswalk.csv")

test_that("the vendored crosswalk holds the remapped rows from both workbooks", {
  x <- read_vendored_crosswalk(vendored_csv())
  expect_equal(sum(x$source_year == "2023-24"), 1532)
  expect_equal(sum(x$source_year == "2021-22"), 1746)
  expect_true(all(x$COMBOKEY != x$ncessch))
  expect_false(anyNA(x$ncessch))
  expect_true(is.logical(x$shared_ncessch))
  expect_equal(sum(x$shared_ncessch), 189)  # all in 2021-22
})

test_that("every NYC school in the 2023-24 crosswalk maps one-to-one", {
  x <- read_vendored_crosswalk(vendored_csv())
  nyc <- x[x$source_year == "2023-24" & substr(x$COMBOKEY, 1, 7) == NYC_CRDC_LEAID, ]
  expect_equal(nrow(nyc), 1532)
  expect_false(any(nyc$shared_ncessch))
})

test_that("the sources file records each workbook's hash", {
  src <- utils::read.csv(file.path("..", "..", "data", "crdc_ncessch_crosswalk_sources.csv"),
                         colClasses = "character")
  expect_setequal(src$source_year, c("2023-24", "2021-22"))
  expect_true(all(grepl("^[0-9a-f]{64}$", src$sha256)))
})

test_that("a program filed against another school's ID keeps its own ID", {
  suppressPackageStartupMessages(library(dplyr))
  # T.G. Barr Head Start (099998) maps onto T G Barr Elementary (000582), which
  # CRDC also reports as itself. Joining the Head Start record would give it the
  # elementary school's grade span.
  crdc <- data.frame(YEAR = "21-22", COMBOKEY = c("040708099998", "040708000582"),
                     LEAID = "0407080", LEA_NAME = "Phoenix Elementary", ARRESTS = 0)
  ccd <- data.frame(ncessch_num = 40708000582, leaid = 407080, lea_name = "Phoenix Elementary",
                    highest_grade_offered = 8, lowest_grade_offered = 0,
                    latitude = 33.4, longitude = -112, enrollment = 600)
  xw <- data.frame(COMBOKEY = "040708099998", ncessch = "040708000582")
  out <- suppressMessages(intersect_crdc_ccd(crdc, ccd, xw))
  expect_equal(out$COMBOKEY, "040708000582")
  s <- crosswalk_match_summary(crdc, ccd, xw)
  expect_equal(s$skipped_sibling, 1)
  expect_equal(s$unmatched, 1)
})

test_that("NYC schools CCD combines both keep the match", {
  suppressPackageStartupMessages(library(dplyr))
  crdc <- data.frame(YEAR = "21-22", COMBOKEY = c("362058000201", "362058000202"),
                     LEAID = NYC_CRDC_LEAID, LEA_NAME = "NEW YORK CITY PUBLIC SCHOOLS", ARRESTS = 0)
  ccd <- data.frame(ncessch_num = 360007700201, leaid = 3600077,
                    lea_name = "NEW YORK CITY GEOGRAPHIC DISTRICT # 2",
                    highest_grade_offered = 12, lowest_grade_offered = 9,
                    latitude = 40.7, longitude = -74, enrollment = 900)
  xw <- data.frame(COMBOKEY = c("362058000201", "362058000202"),
                   ncessch = c("360007700201", "360007700201"))
  out <- suppressMessages(intersect_crdc_ccd(crdc, ccd, xw))
  expect_setequal(out$COMBOKEY, c("362058000201", "362058000202"))
  expect_true(all(out$LEAID == "3600077"))
})

test_that("a mapping CCD lacks never costs a school its direct match", {
  suppressPackageStartupMessages(library(dplyr))
  crdc <- data.frame(YEAR = "15-16", COMBOKEY = "010000200870", LEAID = "0100002",
                     LEA_NAME = "Albertville City", ARRESTS = 0)
  # A later wave's crosswalk points at a successor ID this wave's CCD lacks.
  xw <- data.frame(COMBOKEY = "010000200870", ncessch = "010000299999")
  out <- suppressMessages(intersect_crdc_ccd(crdc, ccd_fixture(), xw))
  expect_equal(out$NCESSCH, "010000200870")
})

test_that("an NYC school whose CCD match has no valid LEAID stops the build", {
  suppressPackageStartupMessages(library(dplyr))
  ccd <- ccd_fixture(); ccd$leaid[1] <- NA
  xw <- data.frame(COMBOKEY = "362058000116", ncessch = "360007700116")
  expect_error(suppressMessages(intersect_crdc_ccd(crdc_fixture(), ccd, xw)),
               "no valid 7-digit LEAID")
})

test_that("crdc_waves() lists the Appendix Workbook for waves with a crosswalk", {
  w <- crdc_waves()
  expect_equal(w$workbook_path[w$year == "23-24"],
               "tmp/data/2023-24-crdc-data/2023-24 Appendix Workbook.xlsx")
  expect_equal(w$workbook_path[w$year == "21-22"],
               "tmp/data/2021-22-crdc-data/2021-22 Appendix Workbook.xlsx")
  expect_true(all(is.na(w$workbook_path[w$year %in% c("17-18", "15-16")])))
})
