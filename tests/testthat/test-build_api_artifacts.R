test_that("build_draws_parquet exports every model from a db path", {
  dbpath <- fixture_draws_db_file(c("unified_m2_mod", "stratified_m2_mod"))
  on.exit(unlink(dbpath), add = TRUE)
  out <- file.path(tempfile(), "parquet")
  res <- build_draws_parquet(dbpath, out)
  expect_equal(res, out)
  files <- list.files(out, recursive = TRUE, pattern = "\\.parquet$")
  expect_true(any(grepl("model_id=unified_m2_mod", files)))
  expect_true(any(grepl("model_id=stratified_m2_mod", files)))
})

test_that("build_api_db writes arrest_summary, state_summary, district_dim, meta", {
  dbpath <- fixture_draws_db_file("unified_m2_mod")
  on.exit(unlink(dbpath), add = TRUE)
  api <- tempfile(fileext = ".duckdb")
  res <- build_api_db(dbpath, api, fixture_enroll_lookup(), fixture_district_dim(),
                      data_release = "test-release")
  expect_equal(res, api)
  acon <- DBI::dbConnect(duckdb::duckdb(), dbdir = api, read_only = TRUE)
  on.exit(DBI::dbDisconnect(acon, shutdown = TRUE), add = TRUE)
  tbls <- DBI::dbListTables(acon)
  expect_true(all(c("arrest_summary", "state_summary", "district_dim", "meta") %in% tbls))
  rel <- DBI::dbGetQuery(acon, "SELECT data_release FROM meta")$data_release
  expect_equal(rel, "test-release")
})

test_that("build_api_db writes the models table the API serves /models from", {
  dbpath <- fixture_draws_db_file("unified_m2_mod")
  on.exit(unlink(dbpath), add = TRUE)
  api <- tempfile(fileext = ".duckdb")
  build_api_db(dbpath, api, fixture_enroll_lookup(), fixture_district_dim(),
               data_release = "test-release")
  acon <- DBI::dbConnect(duckdb::duckdb(), dbdir = api, read_only = TRUE)
  on.exit(DBI::dbDisconnect(acon, shutdown = TRUE), add = TRUE)
  m <- DBI::dbGetQuery(acon, "SELECT * FROM models")
  # api/R/releases.R read_models() reads exactly these columns
  expect_true(all(c("model_id", "family", "sample", "formula", "is_default") %in% names(m)))
  expect_equal(m$model_id, crdc_model_registry()$id)
  expect_equal(m$family, crdc_model_registry()$group)
  # 2026.1 relabels the multi-year sample "pooled"; "three-year" no longer fits
  expect_setequal(unique(m$sample), c("recent-year", "pooled"))
  expect_equal(m$sample[grepl("_m[12]_", m$model_id)], rep("recent-year", 4))
  expect_setequal(m$model_id[m$is_default], c("unified_m2_mod", "stratified_m2_mod"))
  expect_false(anyNA(m$formula))
})

test_that("duckdb_mem_limit_gb returns a positive integer", {
  expect_true(duckdb_mem_limit_gb() >= 8)
})

test_that("CRDC_DUCKDB_CAP_GB caps the DuckDB memory limit", {
  withr::local_envvar(CRDC_DUCKDB_CAP_GB = "")
  expect_equal(duckdb_cap_gb(), 64L)

  withr::local_envvar(CRDC_DUCKDB_CAP_GB = "32")
  expect_equal(duckdb_cap_gb(), 32L)
  expect_lte(duckdb_mem_limit_gb(), 32L)
})

test_that("CRDC_DUCKDB_CAP_GB rejects values that are not whole GB of at least 4", {
  for (bad in c("abc", "2", "32GB", "12.5", "-8")) {
    withr::local_envvar(CRDC_DUCKDB_CAP_GB = bad)
    expect_error(duckdb_cap_gb(), "CRDC_DUCKDB_CAP_GB")
  }
})
