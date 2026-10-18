test_that("local base returns a direct file path (no network, no cache)", {
  withr::with_envvar(c(CRDC_ARTIFACTS = "export"), {
    expect_equal(crdc_path("stages/inputs/three_year_data.parquet"),
                 file.path("export", "stages/inputs/three_year_data.parquet"))
    expect_equal(crdc_path("parquet"), file.path("export", "parquet"))
  })
})

test_that("remote small objects resolve to the hf:// URI for a direct read", {
  withr::with_envvar(c(CRDC_ARTIFACTS = "hf://datasets/civilytics/crdc-school-arrest-rates@civilytics-crdc-arrests-2025.1"), {
    expect_equal(
      crdc_path("stages/inputs/recent_data.parquet"),
      "hf://datasets/civilytics/crdc-school-arrest-rates@civilytics-crdc-arrests-2025.1/stages/inputs/recent_data.parquet")
  })
})

test_that(".crdc_is_big flags draws tree and unified fits only", {
  expect_true(.crdc_is_big("parquet"))
  expect_true(.crdc_is_big("parquet/model_id=unified_m2_mod/YEAR=21-22/LEA_STATE=TX/data_0.parquet"))
  expect_true(.crdc_is_big("stages/models/unified_m2.qs2"))
  expect_false(.crdc_is_big("stages/inputs/recent_data.parquet"))
  expect_false(.crdc_is_big("stages/diagnostics/model_stats.parquet"))
})

test_that(".crdc_http converts an hf:// base + rev to an https resolve URL", {
  expect_equal(
    .crdc_http("hf://datasets/civilytics/crdc-school-arrest-rates@civilytics-crdc-arrests-2025.1",
               "stages/models/unified_m2.qs2"),
    "https://huggingface.co/datasets/civilytics/crdc-school-arrest-rates/resolve/civilytics-crdc-arrests-2025.1/stages/models/unified_m2.qs2")
  expect_equal(
    .crdc_http("hf://datasets/civilytics/crdc-school-arrest-rates", "x.qs2"),
    "https://huggingface.co/datasets/civilytics/crdc-school-arrest-rates/resolve/main/x.qs2")
})

test_that("crdc_use_report_release points reads at the 2025.1 tag, whatever was set", {
  # The reports describe 2025.1; export/ holds whatever the pipeline last built (#42).
  withr::local_envvar(c(CRDC_ARTIFACTS = "export"))
  pinned <- "hf://datasets/civilytics/crdc-school-arrest-rates@civilytics-crdc-arrests-2025.1"
  expect_equal(crdc_use_report_release(), pinned)
  expect_equal(Sys.getenv("CRDC_ARTIFACTS"), pinned)
  expect_equal(crdc_path("stages/inputs/three_year_data.parquet"),
               paste0(pinned, "/stages/inputs/three_year_data.parquet"))
})

test_that("cached big objects are kept per release", {
  cache <- tempfile()
  withr::local_envvar(c(CRDC_CACHE = cache))
  for (rev in c("civilytics-crdc-arrests-2025.1", "main")) {
    dir.create(file.path(cache, rev, "parquet"), recursive = TRUE)
  }
  withr::with_envvar(c(CRDC_ARTIFACTS = "hf://datasets/civilytics/crdc-school-arrest-rates@civilytics-crdc-arrests-2025.1"), {
    expect_equal(crdc_path("parquet"),
                 file.path(cache, "civilytics-crdc-arrests-2025.1", "parquet"))
  })
  withr::with_envvar(c(CRDC_ARTIFACTS = "hf://datasets/civilytics/crdc-school-arrest-rates"), {
    expect_equal(crdc_path("parquet"), file.path(cache, "main", "parquet"))
  })
})
