test_that("open_draws_view exposes predicted_draws as a view over partitioned parquet", {
  # synthetic draws shard mirroring the published schema: partition cols
  # (model_id, YEAR, LEA_STATE) come from the path; the rest are file columns.
  d  <- tempfile()
  pq <- file.path(d, "parquet/model_id=unified_m2_mod/YEAR=21-22/LEA_STATE=RI")
  dir.create(pq, recursive = TRUE)
  drv <- duckdb::duckdb(); con0 <- DBI::dbConnect(drv)
  DBI::dbExecute(con0, sprintf(
    "COPY (SELECT 's' subgroup_id, '1' LEAID, 'WH' RACE, 'M' SEX, 1 draw_id, 3 pred)
       TO '%s' (FORMAT parquet)", file.path(pq, "data_0.parquet")))
  DBI::dbDisconnect(con0, shutdown = TRUE); duckdb::duckdb_shutdown(drv)

  withr::with_envvar(c(CRDC_ARTIFACTS = d), {
    h <- open_draws_view()
    on.exit(close_draws_view(h))
    res <- get_prediction_summary(h$con, model = "unified_m2_mod")
    expect_equal(res$model_id, "unified_m2_mod")
    expect_true("fitted_value" %in% names(res))
  })
})

test_that("read_stage_df reads a tabular stage artifact via crdc_path", {
  d <- tempfile()
  withr::with_envvar(c(CRDC_ARTIFACTS = d), {
    p <- file.path(crdc_path("stages/inputs/recent_data.parquet"))
    dir.create(dirname(p), recursive = TRUE)
    stage_write_parquet(data.frame(LEAID = c("1", "2"), n = c(10L, 20L)), p)
    out <- read_stage_df("stages/inputs/recent_data.parquet")
    expect_equal(nrow(out), 2L)
    expect_setequal(out$LEAID, c("1", "2"))
  })
})

test_that("crdc_cached_path returns local path if present, NA otherwise, never downloads", {
  d <- tempfile(); dir.create(d)
  withr::with_envvar(c(CRDC_ARTIFACTS = d), {
    expect_true(is.na(crdc_cached_path("stages/models/unified_m2.qs2")))   # absent
    p <- file.path(d, "stages/models/unified_m2.qs2"); dir.create(dirname(p), recursive = TRUE)
    writeLines("x", p)
    expect_equal(crdc_cached_path("stages/models/unified_m2.qs2"), p)      # present
  })
  # remote base, nothing cached -> NA (and no network touched)
  cache <- tempfile()
  withr::with_envvar(c(CRDC_ARTIFACTS = "hf://datasets/x/y@z", CRDC_CACHE = cache), {
    expect_true(is.na(crdc_cached_path("stages/models/unified_m2.qs2")))
    # another release's copy is not this release's (#42)
    other <- file.path(cache, "w", "stages/models/unified_m2.qs2")
    dir.create(dirname(other), recursive = TRUE); writeLines("x", other)
    expect_true(is.na(crdc_cached_path("stages/models/unified_m2.qs2")))
    p <- file.path(cache, "z", "stages/models/unified_m2.qs2")
    dir.create(dirname(p), recursive = TRUE); writeLines("x", p)
    expect_equal(crdc_cached_path("stages/models/unified_m2.qs2"), p)
  })
})

test_that("with_model_labels adds a model_label column from the registry", {
  df  <- data.frame(model_id = c("unified_m2_mod", "stratified_m1_mod"), stringsAsFactors = FALSE)
  out <- with_model_labels(df)
  expect_equal(out$model_label, c("Unified (m2)", "Stratified (m1)"))
})

test_that("cv_apply_branding sets the civilytics theme; logo hook gated on magick", {
  old <- ggplot2::theme_get(); on.exit(ggplot2::theme_set(old), add = TRUE)
  # logo = FALSE: applies theme, installs no hook, returns FALSE
  expect_false(cv_apply_branding(logo = FALSE))
  fam <- ggplot2::theme_get()$text$family
  expect_true(!is.null(fam) && nzchar(fam))   # a custom (civilytics) theme is active

  if (requireNamespace("magick", quietly = TRUE)) {
    expect_true(cv_apply_branding(logo = TRUE))                 # hook installed
    knitr::opts_chunk$set(fig.process = NULL)                  # clean up global hook
  } else {
    expect_message(res <- cv_apply_branding(logo = TRUE), "magick not installed")
    expect_false(res)
  }
})

test_that("lea_collapse_2025_1 collapses 2025.1's school rows as release 2025.1 did", {
  # 2025.1's staged files have stu_enroll but no arr_enroll/ref_enroll (#42).
  suppressPackageStartupMessages(library(dplyr))
  row <- function(sch, yr, name, grade, race, sex, arr, ref, enr)
    data.frame(LEA_STATE = "RI", LEAID = "0000001", LEA_NAME = name, SCHID = sch,
               YEAR = yr, RACE = race, SEX = sex, ARRESTS = arr, REFERRALS = ref,
               stu_enroll = enr, highest_grade_offered = grade)
  schools <- rbind(
    row("A", "21-22", "New Name", 12, "BL", "M", 5, 7, 10),
    row("A", "21-22", "New Name", 12, "WH", "F", 0, 1, 20),
    row("A", "21-22", "New Name", 12, "TOTAL", "TOTAL", 5, 8, 30),
    row("B", "21-22", "New Name", 8, "BL", "M", 12, 15, 10),     # both capped at 10
    row("B", "21-22", "New Name", 8, "WH", "F", 1, 1, 5),
    row("B", "21-22", "New Name", 8, "TOTAL", "TOTAL", 13, 16, 15),
    row("C", "21-22", "New Name", 5, "BL", "M", 100, 100, 200),  # below grade 7: dropped
    row("A", "17-18", "Old Name", 12, "BL", "M", 1, 1, 10))
  out <- as.data.frame(dplyr::ungroup(lea_collapse_2025_1(schools)))
  out <- out[order(out$YEAR, out$RACE), ]

  expect_equal(unique(out$LEA_NAME), "New Name")   # the latest wave's name
  y22 <- out[out$YEAR == "21-22", ]
  expect_equal(y22$RACE, c("BL", "TOTAL", "WH"))
  expect_equal(y22$ARRESTS, c(15, 18, 1))
  expect_equal(y22$REFERRALS, c(17, 23, 2))
  expect_equal(y22$stu_enroll, c(20, 45, 25))
  expect_equal(y22$arrest_rate, c(750, 400, 40))
  expect_equal(y22$total_enroll, rep(45, 3))      # race-by-sex cells, TOTAL excluded
  expect_equal(y22$total_referrals, rep(19, 3))
  expect_equal(out$ARRESTS[out$YEAR == "17-18"], 1)
})

test_that("lea_collapse_2025_1 refuses a later release's files", {
  # 2026.1's files carry arr_enroll; running 2025.1's collapse on them would
  # silently apply 2025.1's zero-reading of reserve codes (#42 review).
  later <- data.frame(LEAID = "1", YEAR = "23-24", arr_enroll = 1, stu_enroll = 1,
                      highest_grade_offered = 8)
  expect_error(lea_collapse_2025_1(later), "crdc_lea_collapse")
})
