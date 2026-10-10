# fetch-releases.sh is what the container runs before plumber starts. A file://
# template stands in for the Hugging Face resolve URL.
fetch_script <- normalizePath(file.path("..", "..", "fetch-releases.sh"))

run_fetch <- function(env) {
  skip_if(!nzchar(Sys.which("curl")), "curl is not installed")
  out <- suppressWarnings(system2("bash", fetch_script, env = env, stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  list(status = if (is.null(status)) 0L else status, output = out)
}

src_dir <- function() {
  dir <- tempfile("hf-"); dir.create(dir)
  for (r in c("2025.1", "2026.1")) {
    tag_dir <- file.path(dir, paste0("civilytics-crdc-arrests-", r))
    dir.create(tag_dir)
    writeLines(r, file.path(tag_dir, "summary.duckdb"))
  }
  dir
}

test_that("each release in RELEASES is fetched from its tag into API_DATA_DIR", {
  skip_on_os("windows")
  src <- src_dir(); dest <- tempfile("data-")
  res <- run_fetch(c(
    "RELEASES='2025.1, 2026.1'", sprintf("API_DATA_DIR=%s", dest),
    sprintf("DATA_URL_TEMPLATE=file://%s/civilytics-crdc-arrests-{release}/summary.duckdb", src)))
  expect_equal(res$status, 0L, info = paste(res$output, collapse = "\n"))
  expect_equal(readLines(file.path(dest, "2025.1.duckdb")), "2025.1")
  expect_equal(readLines(file.path(dest, "2026.1.duckdb")), "2026.1")
})

test_that("a release already on disk is not fetched again", {
  skip_on_os("windows")
  src <- src_dir(); dest <- tempfile("data-"); dir.create(dest)
  writeLines("kept", file.path(dest, "2025.1.duckdb"))
  res <- run_fetch(c("RELEASES=2025.1", sprintf("API_DATA_DIR=%s", dest),
    sprintf("DATA_URL_TEMPLATE=file://%s/civilytics-crdc-arrests-{release}/summary.duckdb", src)))
  expect_equal(res$status, 0L)
  expect_equal(readLines(file.path(dest, "2025.1.duckdb")), "kept")
})

test_that("a failed fetch exits non-zero and leaves no partial file behind", {
  skip_on_os("windows")
  src <- src_dir(); dest <- tempfile("data-")
  res <- run_fetch(c("RELEASES=2099.1", sprintf("API_DATA_DIR=%s", dest),
    sprintf("DATA_URL_TEMPLATE=file://%s/civilytics-crdc-arrests-{release}/summary.duckdb", src)))
  expect_false(res$status == 0L)
  expect_false(file.exists(file.path(dest, "2099.1.duckdb")))
})

test_that("a template without {release} is refused", {
  skip_on_os("windows")
  res <- run_fetch(c("RELEASES=2025.1", sprintf("API_DATA_DIR=%s", tempfile()),
                     "DATA_URL_TEMPLATE=https://example.org/summary.duckdb"))
  expect_false(res$status == 0L)
  expect_match(paste(res$output, collapse = "\n"), "\\{release\\}")
})
