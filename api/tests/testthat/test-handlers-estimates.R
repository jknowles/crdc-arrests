test_that("handle_estimates returns rate+count with requested interval", {
  res <- handle_estimates(REL_2025, leaid="0100005", state=NULL, race="BL", sex="M",
                          year="21-22", model="unified_m2", interval="95",
                          limit="100", page="0")
  expect_equal(res$status, "success")
  row <- res$data[[1]]
  expect_equal(row$leaid, "0100005")
  expect_equal(row$rate_median, 0.05)
  expect_equal(row$rate_lower, 0.02)   # from rate_lower_95
  expect_equal(row$rate_upper, 0.10)
  expect_equal(res$meta$model, "unified_m2_mod")
  expect_equal(res$meta$interval, 95L)
  expect_equal(res$meta$data_release, "2025.1")
})

test_that("handle_estimates rejects bad race", {
  expect_error(handle_estimates(REL_2025, leaid=NULL, state=NULL, race="ZZ", sex=NULL,
    year=NULL, model=NULL, interval=NULL, limit=NULL, page=NULL),
    class = "api_bad_request")
})

test_that("handle_estimates rejects invalid state code", {
  expect_error(handle_estimates(REL_2025, leaid=NULL, state="ZZ", race=NULL, sex=NULL,
    year=NULL, model=NULL, interval=NULL, limit=NULL, page=NULL),
    class = "api_bad_request")
})

test_that("years are validated against the requested release", {
  res <- handle_estimates(REL_2026, leaid="0100005", state=NULL, race=NULL, sex=NULL,
    year="23-24", model=NULL, interval=NULL, limit=NULL, page=NULL)
  expect_equal(res$data[[1]]$year, "23-24")
  expect_equal(res$meta$data_release, "2026.1")
  expect_error(handle_estimates(REL_2025, leaid="0100005", state=NULL, race=NULL,
    sex=NULL, year="23-24", model=NULL, interval=NULL, limit=NULL, page=NULL),
    class = "api_bad_request")
})

test_that("models are validated against the requested release's registry", {
  # unified_m5 is in the 2025.1 registry but not in the 2026.1 fixture's table
  expect_error(handle_estimates(REL_2026, leaid=NULL, state=NULL, race=NULL, sex=NULL,
    year=NULL, model="unified_m5", interval=NULL, limit=NULL, page=NULL),
    class = "api_bad_request")
})

test_that("2025.1 rows carry is_aggregate = FALSE and no parent_leaid", {
  res <- handle_estimates(REL_2025, leaid="0100005", state=NULL, race=NULL, sex=NULL,
    year=NULL, model=NULL, interval=NULL, limit=NULL, page=NULL)
  expect_false(res$data[[1]]$is_aggregate)
  expect_null(res$data[[1]]$parent_leaid)
})

test_that("2026.1 has the NYC citywide aggregate row and flags its districts", {
  res <- handle_estimates(REL_2026, leaid=NULL, state="NY", race=NULL, sex=NULL,
    year="23-24", model=NULL, interval=NULL, limit=NULL, page=NULL)
  by_id <- setNames(res$data, vapply(res$data, function(r) r$leaid, character(1)))
  expect_true(by_id[["3620580"]]$is_aggregate)
  expect_null(by_id[["3620580"]]$parent_leaid)
  expect_false(by_id[["3600077"]]$is_aggregate)
  expect_equal(by_id[["3600077"]]$parent_leaid, "3620580")
})
