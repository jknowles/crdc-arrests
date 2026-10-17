# The release a run builds is set once, in R/data_release.R. api_db stamps it
# into the API DB and the publish scripts tag the Hugging Face upload with it.

test_that("publish_release defaults to DATA_RELEASE", {
  expect_equal(publish_release(), DATA_RELEASE)
  expect_equal(publish_release(db_release = DATA_RELEASE), DATA_RELEASE)
})

test_that("publish_release lets an explicit release override the default", {
  expect_equal(publish_release(requested = "civilytics-crdc-arrests-1999.1",
                               db_release = "civilytics-crdc-arrests-1999.1"),
               "civilytics-crdc-arrests-1999.1")
})

test_that("publish_release refuses a DB stamped with a different release", {
  expect_error(publish_release(requested = "civilytics-crdc-arrests-1999.2",
                               db_release = "civilytics-crdc-arrests-1999.1"),
               "1999.1.*1999.2")
})

test_that("no pipeline or publish file hard-codes a release tag", {
  root <- normalizePath(file.path("..", ".."))
  files <- c(list.files(file.path(root, "R"), "\\.R$", full.names = TRUE),
             list.files(file.path(root, "scripts"), "\\.R$", full.names = TRUE),
             file.path(root, "_targets.R"))
  # crdc_path() pins the reports to 2025.1 on purpose; it is the release the
  # white paper reads, not the one a run builds.
  allowed <- file.path(root, c("R/data_release.R", "R/crdc_path.R"))
  hits <- Filter(function(f) {
    any(grepl("civilytics-crdc-arrests-[0-9]{4}\\.[0-9]+", readLines(f, warn = FALSE)))
  }, setdiff(files, allowed))
  expect_equal(basename(hits), character(0))
})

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
