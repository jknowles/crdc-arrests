test_that("release ids drop the tag prefix, and tags add it back", {
  expect_equal(release_id_from_meta("civilytics-crdc-arrests-2025.1"), "2025.1")
  expect_equal(release_id_from_meta("2026.1"), "2026.1")
  expect_equal(release_tag("2026.1"), "civilytics-crdc-arrests-2026.1")
})

test_that("load_releases opens one read-only context per release", {
  expect_setequal(names(TEST_RELEASES$releases), c("2025.1", "2026.1"))
  expect_equal(REL_2025$id, "2025.1")
  expect_equal(REL_2026$tag, "civilytics-crdc-arrests-2026.1")
  expect_error(DBI::dbExecute(REL_2026$con, "CREATE TABLE t (x INTEGER)"))
})

test_that("latest is the highest release loaded, not the last one listed", {
  rs <- load_releases(c("2026.1", "2025.1"), data_dir = TEST_DATA_DIR)
  on.exit(close_releases(rs))
  expect_equal(rs$latest, "2026.1")
})

test_that("with only 2025.1 loaded, latest is 2025.1 and 2026.1 is refused", {
  dir <- fixture_data_dir("2025.1")
  rs <- load_releases("2025.1", data_dir = dir)
  on.exit(close_releases(rs))
  expect_equal(rs$latest, "2025.1")
  expect_equal(resolve_release(rs, NULL)$id, "2025.1")
  expect_error(resolve_release(rs, "2026.1"), class = "api_bad_request")
})

test_that("load_releases fails fast when a DB's meta names another release", {
  dir <- tempfile("api-data-"); dir.create(dir)
  fixture_api_db(file.path(dir, "2026.1.duckdb"))   # a 2025.1 DB under the 2026.1 name
  expect_error(load_releases("2026.1", data_dir = dir), "2025.1")
})

test_that("load_releases fails fast when a release's DB is missing", {
  dir <- tempfile("api-data-"); dir.create(dir)
  expect_error(load_releases("2025.1", data_dir = dir), "2025.1")
})

test_that("resolve_release maps empty and latest to the latest release", {
  expect_equal(resolve_release(TEST_RELEASES, NULL)$id, "2026.1")
  expect_equal(resolve_release(TEST_RELEASES, "")$id, "2026.1")
  expect_equal(resolve_release(TEST_RELEASES, "latest")$id, "2026.1")
  expect_equal(resolve_release(TEST_RELEASES, "2025.1")$id, "2025.1")
})

test_that("resolve_release rejects an unknown release with api_bad_request", {
  expect_error(resolve_release(TEST_RELEASES, "2099.1"), class = "api_bad_request")
  expect_error(resolve_release(TEST_RELEASES, "civilytics-crdc-arrests-2025.1"),
               class = "api_bad_request")
})

test_that("each release reads its years from its own DB", {
  expect_equal(REL_2025$years, "21-22")
  expect_equal(REL_2026$years, c("21-22", "23-24"))
})

test_that("2025.1 uses the static model registry; 2026.1 reads its models table", {
  ids25 <- vapply(REL_2025$models, function(m) m$model_id, character(1))
  expect_length(ids25, 10)
  expect_true("three-year" %in% vapply(REL_2025$models, function(m) m$sample, character(1)))

  samples26 <- vapply(REL_2026$models, function(m) m$sample, character(1))
  expect_equal(samples26, c("recent-year", "pooled"))
  expect_equal(REL_2026$default_model, "unified_m2_mod")
})

test_that("load_releases_from_env reads RELEASES and API_DATA_DIR", {
  withr::local_envvar(RELEASES = "2025.1, 2026.1", API_DATA_DIR = TEST_DATA_DIR,
                      API_DB_PATH = NA)
  rs <- load_releases_from_env()
  on.exit(close_releases(rs))
  expect_setequal(names(rs$releases), c("2025.1", "2026.1"))
})

test_that("without RELEASES, load_releases_from_env serves API_DB_PATH alone", {
  withr::local_envvar(RELEASES = NA, API_DB_PATH = TEST_API_DB)
  rs <- load_releases_from_env()
  on.exit(close_releases(rs))
  expect_equal(names(rs$releases), "2025.1")
  expect_equal(rs$latest, "2025.1")
})

test_that("handle_releases lists each release, its years, tag and the default", {
  res <- handle_releases(TEST_RELEASES)
  expect_equal(res$status, "success")
  ids <- vapply(res$data, function(r) r$release, character(1))
  expect_equal(ids, c("2026.1", "2025.1"))   # newest first
  r26 <- res$data[[1]]
  expect_true(r26$is_latest)
  expect_equal(unlist(r26$years), c("21-22", "23-24"))
  expect_equal(r26$tag, "civilytics-crdc-arrests-2026.1")
  expect_false(res$data[[2]]$is_latest)
  expect_equal(res$meta$latest, "2026.1")
  expect_equal(res$meta$data_release, "2026.1")
})

test_that("handle_releases carries change notes from release_notes.json", {
  notes <- tempfile(fileext = ".json")
  jsonlite::write_json(list("2025.1" = "First release."), notes, auto_unbox = TRUE)
  res <- handle_releases(TEST_RELEASES, notes_path = notes)
  by_id <- setNames(res$data, vapply(res$data, function(r) r$release, character(1)))
  expect_equal(by_id[["2025.1"]]$notes, "First release.")
  expect_null(by_id[["2026.1"]]$notes)
})
