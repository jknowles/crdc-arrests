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

test_that("read_crdc_crosswalk reads Appendix K from the real 2023-24 workbook", {
  skip_if_not_installed("readxl")
  path <- file.path("..", "..", "tmp", "data", "2023-24-crdc-data",
                    "2023-24 Appendix Workbook.xlsx")
  skip_if_not(file.exists(path), "2023-24 Appendix Workbook not staged in tmp/data")
  x <- read_crdc_crosswalk(path, "2023-24")
  expect_equal(nrow(x), 97094)
  expect_true(all(nchar(stats::na.omit(x$ncessch)) == 12))
  expect_equal(sum(x$COMBOKEY != x$ncessch, na.rm = TRUE), 1532)
})

test_that("crdc_waves() lists the Appendix Workbook for waves with a crosswalk", {
  w <- crdc_waves()
  expect_equal(w$workbook_path[w$year == "23-24"],
               "tmp/data/2023-24-crdc-data/2023-24 Appendix Workbook.xlsx")
  expect_equal(w$workbook_path[w$year == "21-22"],
               "tmp/data/2021-22-crdc-data/2021-22 Appendix Workbook.xlsx")
  expect_true(all(is.na(w$workbook_path[w$year %in% c("17-18", "15-16")])))
})
