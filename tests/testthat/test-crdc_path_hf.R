# Tests for the HuggingFace auth + retry hardening in R/crdc_path.R.
# Pure logic only — no network. (.crdc_hf_token / .crdc_hf_auth / .crdc_with_retry
# are sourced via setup.R.)

test_that(".crdc_hf_token reads HF_TOKEN, then HUGGING_FACE_HUB_TOKEN, else ''", {
  withr::local_envvar(c(HF_TOKEN = "", HUGGING_FACE_HUB_TOKEN = ""))
  expect_identical(.crdc_hf_token(), "")

  withr::local_envvar(c(HF_TOKEN = "hf_primary"))
  expect_identical(.crdc_hf_token(), "hf_primary")

  withr::local_envvar(c(HF_TOKEN = "", HUGGING_FACE_HUB_TOKEN = "hf_fallback"))
  expect_identical(.crdc_hf_token(), "hf_fallback")
})

test_that(".crdc_with_retry returns immediately on success without sleeping", {
  calls <- 0L
  out <- .crdc_with_retry(function() { calls <<- calls + 1L; 42 }, base_wait = 0)
  expect_equal(out, 42)
  expect_equal(calls, 1L)
})

test_that(".crdc_with_retry retries a 429 then succeeds", {
  calls <- 0L
  fn <- function() {
    calls <<- calls + 1L
    if (calls < 3L) stop("HTTP 429 rate limit exceeded")
    "ok"
  }
  expect_message(
    out <- .crdc_with_retry(fn, tries = 5L, base_wait = 0),
    "attempt 1/5"
  )
  expect_equal(out, "ok")
  expect_equal(calls, 3L)
})

test_that(".crdc_with_retry re-raises a non-retryable error immediately", {
  calls <- 0L
  fn <- function() { calls <<- calls + 1L; stop("syntax error near 'FROM'") }
  expect_error(.crdc_with_retry(fn, tries = 5L, base_wait = 0), "syntax error")
  expect_equal(calls, 1L)  # not retried
})

test_that(".crdc_with_retry gives up after exhausting attempts on persistent 429", {
  calls <- 0L
  fn <- function() { calls <<- calls + 1L; stop("HTTP Error 429") }
  expect_error(.crdc_with_retry(fn, tries = 3L, base_wait = 0), "429")
  expect_equal(calls, 3L)
})

test_that(".crdc_hf_auth is a no-op (no error) when no token is set", {
  withr::local_envvar(c(HF_TOKEN = "", HUGGING_FACE_HUB_TOKEN = ""))
  con <- DBI::dbConnect(duckdb::duckdb())
  on.exit({ DBI::dbDisconnect(con, shutdown = TRUE) }, add = TRUE)
  expect_identical(.crdc_hf_auth(con), con)
})

# --- Mirroring the draws tree (#42) -----------------------------------------
# A DuckDB glob over the hive-partitioned tree lists each partition separately,
# ~1,800 HF API calls against a quota of 500-1,000 per 5 minutes. The mirror lists
# the tree once, paged, and downloads each file through its resolve URL.

test_that(".crdc_next_link returns the Link header's next page, or NULL", {
  next_url <- "https://huggingface.co/api/datasets/a/b/tree/r/parquet?cursor=xyz"
  expect_equal(.crdc_next_link(list(link = sprintf('<%s>; rel="next"', next_url))), next_url)
  expect_null(.crdc_next_link(list(`content-type` = "application/json")))
  expect_null(.crdc_next_link(list(link = '<https://x>; rel="prev"')))
})

test_that(".crdc_hf_list follows the pages and keeps files only", {
  pages <- list(
    list(body = '[{"type":"directory","path":"parquet/model_id=m"},
                  {"type":"file","path":"parquet/model_id=m/YEAR=21-22/data_0.parquet"},
                  {"type":"file","path":"parquet/model_id=m/YEAR=21-22/data_1.parquet"}]',
         headers = list(link = '<https://next.page>; rel="next"')),
    list(body = '[{"type":"file","path":"parquet/model_id=n/YEAR=21-22/data_0.parquet"}]',
         headers = list()))
  urls <- character(0)
  fetch <- function(url) { urls <<- c(urls, url); pages[[length(urls)]] }
  files <- .crdc_hf_list("civilytics/x", "rel-1", "parquet", fetch = fetch)
  expect_equal(files, c("parquet/model_id=m/YEAR=21-22/data_0.parquet",
                        "parquet/model_id=m/YEAR=21-22/data_1.parquet",
                        "parquet/model_id=n/YEAR=21-22/data_0.parquet"))
  expect_equal(urls[1], "https://huggingface.co/api/datasets/civilytics/x/tree/rel-1/parquet?recursive=true&expand=false")
  expect_equal(urls[2], "https://next.page")
})

test_that(".crdc_mirror_parquet downloads the listed files and moves them into place", {
  local <- file.path(tempfile(), "rel-1", "parquet")
  files <- c("parquet/model_id=m/YEAR=21-22/data_0.parquet",
             "parquet/model_id=n/YEAR=21-22/data_0.parquet")
  got <- NULL
  download <- function(urls, destfiles) {
    got <<- urls
    for (f in destfiles) { dir.create(dirname(f), recursive = TRUE); writeLines("x", f) }
  }
  .crdc_mirror_parquet("hf://datasets/civilytics/x@rel-1", "parquet", local,
                       list_files = function(...) files, download = download)
  expect_equal(got, paste0("https://huggingface.co/datasets/civilytics/x/resolve/rel-1/", files))
  expect_true(file.exists(file.path(local, "model_id=m/YEAR=21-22/data_0.parquet")))
  expect_true(file.exists(file.path(local, "model_id=n/YEAR=21-22/data_0.parquet")))
  expect_false(dir.exists(paste0(local, ".partial")))
})

test_that(".crdc_mirror_parquet leaves no mirror behind when a download fails", {
  local <- file.path(tempfile(), "rel-1", "parquet")
  download <- function(urls, destfiles) {
    dir.create(dirname(destfiles[1]), recursive = TRUE); writeLines("x", destfiles[1])
    stop("HTTP 429 from resolve")
  }
  expect_error(
    .crdc_mirror_parquet("hf://datasets/civilytics/x@rel-1", "parquet", local,
                         list_files = function(...) c("parquet/a/data_0.parquet",
                                                      "parquet/b/data_0.parquet"),
                         download = download),
    "429")
  expect_false(dir.exists(local))
})
