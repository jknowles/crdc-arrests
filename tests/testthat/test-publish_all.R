# scripts/publish_all.R, run as a dry run against stand-in artifacts. HF_TOKEN is
# a dummy so the auth check passes; --no-tag skips the network lookup of tags.
stamp_db <- function(path, release) {
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbWriteTable(con, "meta", data.frame(data_release = release))
  path
}

run_publish_all_dry <- function(db_release, ...) {
  d <- tempfile()
  dir.create(file.path(d, "parquet"), recursive = TRUE)
  dir.create(file.path(d, "stages"))
  db <- stamp_db(file.path(d, "api.duckdb"), db_release)
  root <- normalizePath(file.path("..", ".."))
  withr::with_dir(root, suppressWarnings(system2(
    file.path(R.home("bin"), "Rscript"),
    c("scripts/publish_all.R", "--no-tag", ...,
      paste0("--parquet-dir=", file.path(d, "parquet")),
      paste0("--db=", db),
      paste0("--stages-dir=", file.path(d, "stages"))),
    env = "HF_TOKEN=hf_test", stdout = TRUE, stderr = TRUE)))
}

test_that("publish_all plans the DATA_RELEASE upload when the DB agrees", {
  out <- run_publish_all_dry(DATA_RELEASE)
  expect_null(attr(out, "status"))
  expect_true(any(grepl(paste("release: ", DATA_RELEASE), out, fixed = TRUE)))
})

test_that("publish_all stops when the DB carries another release's stamp", {
  out <- run_publish_all_dry("civilytics-crdc-arrests-1999.1")
  expect_false(is.null(attr(out, "status")))
  expect_true(any(grepl("civilytics-crdc-arrests-1999.1", out, fixed = TRUE)))
})

test_that("publish_all mirrors stages/, so a file gone locally leaves the release", {
  out <- run_publish_all_dry(DATA_RELEASE)
  stages_plan <- grep("[stages]", out, fixed = TRUE, value = TRUE)
  expect_length(stages_plan, 1)
  expect_match(stages_plan, "--delete '*'", fixed = TRUE)
})
