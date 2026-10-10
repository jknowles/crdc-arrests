test_that("handle_districts searches by name and state", {
  res <- handle_districts(REL_2025, q="Alpha", state=NULL, limit="10", offset="0")
  expect_equal(res$data[[1]]$leaid, "0100005")
  expect_equal(res$data[[1]]$lea_name, "Alpha SD")
  expect_equal(res$meta$data_release, "2025.1")
})

test_that("handle_districts returns parent_leaid and is_aggregate in 2026.1", {
  res <- handle_districts(REL_2026, q="", state="NY", limit="10", offset="0")
  by_id <- setNames(res$data, vapply(res$data, function(r) r$leaid, character(1)))
  expect_equal(by_id[["3600077"]]$parent_leaid, "3620580")
  expect_true(by_id[["3620580"]]$is_aggregate)
  expect_null(by_id[["3620580"]]$parent_leaid)
})

test_that("handle_models lists all 10 with a default flag", {
  res <- handle_models(REL_2025)
  ids <- vapply(res$data, function(m) m$model_id, character(1))
  expect_length(ids, 10)
  expect_equal(res$meta$total, 10)
  defaults <- Filter(function(m) isTRUE(m$is_default), res$data)
  expect_true("unified_m2_mod" %in% vapply(defaults, function(m) m$model_id, character(1)))
  expect_equal(res$meta$data_release, "2025.1")
})

test_that("handle_models reads 2026.1's models table with pooled labels", {
  res <- handle_models(REL_2026)
  expect_equal(res$meta$total, 2)
  expect_equal(res$data[[2]]$sample, "pooled")
  expect_true(res$data[[1]]$is_default)
  expect_equal(res$meta$data_release, "2026.1")
})

test_that("handle_draws returns HF shard url + duckdb snippet, not draws", {
  res <- handle_draws(REL_2025, state="AL", race="BL", sex="M", year="21-22",
                      model="unified_m2")
  # hf:// protocol (DuckDB can glob it; https resolve URLs reject globs) +
  # full model_id/YEAR/LEA_STATE partition depth, in order
  expect_match(res$data$parquet_url, "^hf://datasets/civilytics/crdc-school-arrest-rates")
  expect_match(res$data$parquet_url, "model_id=unified_m2_mod/YEAR=21-22/LEA_STATE=AL/[*][.]parquet$")
  expect_match(res$data$duckdb_sql, "read_parquet")
  expect_equal(res$meta$data_release, "2025.1")
})

test_that("handle_draws pins the parquet URL to the release's tag", {
  res25 <- handle_draws(REL_2025, state="AL", race=NULL, sex=NULL, year=NULL, model=NULL)
  expect_match(res25$data$parquet_url,
    "^hf://datasets/civilytics/crdc-school-arrest-rates@civilytics-crdc-arrests-2025[.]1/parquet/")
  res26 <- handle_draws(REL_2026, state="NY", race=NULL, sex=NULL, year="23-24", model=NULL)
  expect_match(res26$data$parquet_url, "@civilytics-crdc-arrests-2026[.]1/parquet/")
  expect_match(res26$data$duckdb_sql, "@civilytics-crdc-arrests-2026[.]1/")
})

test_that("handle_draws validates year against the requested release", {
  expect_error(handle_draws(REL_2025, state=NULL, race=NULL, sex=NULL, year="23-24",
    model=NULL), class = "api_bad_request")
})

test_that("handle_draws rejects invalid state with api_bad_request", {
  expect_error(
    handle_draws(REL_2025, state="ZZ", race="BL", sex="M", year="21-22", model="unified_m2"),
    class = "api_bad_request"
  )
})

test_that("handle_draws keeps partition depth with wildcards when year/state omitted", {
  res <- handle_draws(REL_2025, state=NULL, race="BL", sex="M", year=NULL, model="unified_m2")
  # all three partition levels must be present (wildcards for the unfiltered
  # ones) so the glob depth matches model_id/YEAR/LEA_STATE on disk
  expect_match(res$data$parquet_url, "^hf://")
  expect_match(res$data$parquet_url, "model_id=unified_m2_mod/[*]/[*]/[*][.]parquet$")
})

test_that("handle_districts rejects invalid state with api_bad_request", {
  expect_error(
    handle_districts(REL_2025, q=NULL, state="ZZ", limit="10", offset="0"),
    class = "api_bad_request"
  )
})
