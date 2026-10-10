VINTAGE_ENV <- list(RELEASES = "2025.1,2026.1", API_DATA_DIR = TEST_DATA_DIR)

test_that("API boots and serves /health, /estimates, /openapi.json", {
  skip_if_no_server_deps()
  base <- start_api(8137L, VINTAGE_ENV)

  est <- httr2::resp_body_json(get_raw(base, "/api/v1/estimates?leaid=0100005&model=unified_m2"))
  expect_equal(est$status, "success")
  expect_equal(est$data[[1]]$leaid, "0100005")

  # plumber serves the OpenAPI spec at the root /openapi.json
  spec <- get_raw(base, "/openapi.json")
  expect_equal(httr2::resp_status(spec), 200)
})

test_that("an unset or latest release serves 2026.1; a pinned one serves that release", {
  skip_if_no_server_deps()
  base <- start_api(8141L, VINTAGE_ENV)
  body <- function(path) httr2::resp_body_json(get_raw(base, path))

  expect_equal(body("/api/v1/estimates?year=23-24")$meta$data_release, "2026.1")
  expect_equal(body("/api/v1/estimates?release=latest")$meta$data_release, "2026.1")
  pinned <- body("/api/v1/estimates/0100005?release=2025.1")
  expect_equal(pinned$meta$data_release, "2025.1")
  expect_equal(vapply(pinned$data, function(r) r$year, character(1)), "21-22")

  # every data endpoint takes the parameter and reports the release it served
  for (path in c("/api/v1/?release=2025.1", "/api/v1/models?release=2025.1",
                 "/api/v1/districts?release=2025.1", "/api/v1/states?release=2025.1",
                 "/api/v1/states/AL?release=2025.1", "/api/v1/draws?release=2025.1",
                 "/api/v1/estimates?release=2025.1")) {
    expect_equal(body(path)$meta$data_release, "2025.1", info = path)
  }
})

test_that("an unknown release, or a year outside the release, returns 400", {
  skip_if_no_server_deps()
  base <- start_api(8142L, VINTAGE_ENV)
  resp <- get_raw(base, "/api/v1/estimates?release=2099.1")
  expect_equal(httr2::resp_status(resp), 400L)
  expect_match(httr2::resp_body_json(resp)$error, "release")

  resp2 <- get_raw(base, "/api/v1/estimates?release=2025.1&year=23-24")
  expect_equal(httr2::resp_status(resp2), 400L)
})

test_that("/releases lists both vintages and the default", {
  skip_if_no_server_deps()
  base <- start_api(8143L, VINTAGE_ENV)
  res <- httr2::resp_body_json(get_raw(base, "/api/v1/releases"))
  expect_equal(res$status, "success")
  expect_equal(vapply(res$data, function(r) r$release, character(1)), c("2026.1", "2025.1"))
  expect_equal(res$meta$latest, "2026.1")
})

test_that("without RELEASES the API serves API_DB_PATH as its only release", {
  skip_if_no_server_deps()
  base <- start_api(8144L, list(API_DB_PATH = normalizePath(TEST_API_DB)))
  res <- httr2::resp_body_json(get_raw(base, "/api/v1/estimates?leaid=0100005"))
  expect_equal(res$meta$data_release, "2025.1")
})

test_that("invalid input returns a 400 error envelope, not a bare 500", {
  skip_if_no_server_deps()
  base <- start_api(8138L, VINTAGE_ENV)

  # unknown model -> 400 with the {status,data,error,meta} envelope (NOT a bare 500)
  resp <- get_raw(base, "/api/v1/estimates?leaid=0100005&model=bogus_xyz")
  expect_equal(httr2::resp_status(resp), 400L)
  body <- httr2::resp_body_json(resp)
  expect_equal(body$status, "error")
  expect_null(body$data)
  expect_match(body$error, "model", ignore.case = TRUE)

  # invalid interval is also a validation error -> 400
  resp2 <- get_raw(base, "/api/v1/estimates?leaid=0100005&model=unified_m2&interval=42")
  expect_equal(httr2::resp_status(resp2), 400L)
  expect_equal(httr2::resp_body_json(resp2)$status, "error")
})

test_that("error responses carry a single no-store Cache-Control, not immutable", {
  skip_if_no_server_deps()
  base <- start_api(8139L, VINTAGE_ENV)
  cache_control <- function(path) httr2::resp_headers(get_raw(base, path))[["Cache-Control"]]

  # a validation error (400, routed through pr_set_error) must not be cached
  resp <- get_raw(base, "/api/v1/estimates?leaid=0100005&model=bogus_xyz")
  expect_equal(httr2::resp_status(resp), 400L)
  cc <- httr2::resp_headers(resp)[["Cache-Control"]]
  expect_length(cc, 1)
  expect_equal(cc, "no-store")

  # an unknown release is a validation error too, even though it looks pinned
  expect_equal(cache_control("/api/v1/estimates?release=2099.1"), "no-store")

  # an unmatched route (404, never reaches pr_set_error) must not be cached either
  resp2 <- get_raw(base, "/definitely-not-a-real-path")
  expect_equal(httr2::resp_status(resp2), 404L)
  cc2 <- httr2::resp_headers(resp2)[["Cache-Control"]]
  expect_length(cc2, 1)
  expect_equal(cc2, "no-store")
})

test_that("pinned responses cache for a year at the CDN; unpinned ones for a day", {
  skip_if_no_server_deps()
  base <- start_api(8145L, VINTAGE_ENV)
  cache_control <- function(path) {
    resp <- get_raw(base, path)
    expect_equal(httr2::resp_status(resp), 200L, info = path)
    httr2::resp_headers(resp)[["Cache-Control"]]
  }

  # A pinned release never changes, so it caches long at the CDN but only briefly
  # in browsers: a bad response can be recalled by purging the edge rather than
  # waiting out a year of pinned browser caches. See CACHE_PINNED in plumber.R.
  cc <- cache_control("/api/v1/estimates?leaid=0100005&release=2025.1")
  expect_length(cc, 1)
  expect_equal(cc, "public, max-age=600, s-maxage=31536000")
  # `immutable` tells browsers to skip revalidation even on an explicit reload,
  # which makes a poisoned response unrecoverable from the client side.
  expect_no_match(cc, "immutable")

  # What "latest" means changes at each release, so the edge rechecks daily.
  for (path in c("/api/v1/estimates?leaid=0100005", "/api/v1/estimates?release=latest",
                 "/api/v1/releases", "/api/v1/models")) {
    expect_equal(cache_control(path), "public, max-age=600, s-maxage=86400", info = path)
  }
})

test_that("every response carries CORS headers, whatever the status", {
  skip_if_no_server_deps()
  base <- start_api(8140L, VINTAGE_ENV)
  origin <- list(Origin = "https://pages.civilytics.org")

  # A browser blocks the response unless Access-Control-Allow-Origin is present,
  # so it must survive the success path, the 400 error handler, and the 404
  # handler alike -- each of which builds its response differently.
  for (path in c("/api/v1/estimates?leaid=0100005&model=unified_m2",  # 200
                 "/api/v1/estimates?leaid=0100005&model=bogus_xyz",   # 400
                 "/definitely-not-a-real-path")) {                    # 404
    resp <- get_raw(base, path, headers = origin)
    acao <- httr2::resp_headers(resp)[["Access-Control-Allow-Origin"]]
    expect_length(acao, 1)
    expect_equal(acao, "*")
  }

  # Preflight short-circuits before routing, so it answers on any path.
  pre <- get_raw(base, "/api/v1/estimates", method = "OPTIONS", headers = origin)
  expect_equal(httr2::resp_status(pre), 204L)
  expect_equal(httr2::resp_headers(pre)[["Access-Control-Allow-Origin"]], "*")
  expect_match(httr2::resp_headers(pre)[["Access-Control-Allow-Methods"]], "GET")
})
