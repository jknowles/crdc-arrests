test_that("handle_states returns state aggregates", {
  res <- handle_states(REL_2025, state="AL", race="BL", sex="M", year="21-22",
                       model="unified_m2", interval="80", limit="100", page="0")
  expect_equal(res$status, "success")
  row <- res$data[[1]]
  expect_equal(row$state, "AL")
  expect_equal(row$rate_lower, 0.02)  # rate_lower_80
  expect_null(row$leaid)              # state grain has no LEAID
  expect_null(row$is_aggregate)       # nor a district aggregate flag
  expect_equal(res$meta$data_release, "2025.1")
})

test_that("handle_states rejects invalid state code", {
  expect_error(handle_states(REL_2025, state="ZZ", race=NULL, sex=NULL, year=NULL,
    model=NULL, interval=NULL, limit=NULL, page=NULL),
    class = "api_bad_request")
})

test_that("handle_states validates year against the requested release", {
  res <- handle_states(REL_2026, state="NY", race=NULL, sex=NULL, year="23-24",
    model=NULL, interval=NULL, limit=NULL, page=NULL)
  expect_equal(res$meta$total, 1)
  expect_error(handle_states(REL_2025, state=NULL, race=NULL, sex=NULL, year="23-24",
    model=NULL, interval=NULL, limit=NULL, page=NULL), class = "api_bad_request")
})
