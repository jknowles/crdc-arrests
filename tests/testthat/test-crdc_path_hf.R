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

# --- Hardening the mirror (#48) ---------------------------------------------

# A stand-in for download: writes each file, so the mirror has something to move.
write_files <- function(urls, destfiles) {
  for (f in destfiles) {
    dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
    writeLines("x", f)
  }
}

mirror_once <- function(local, download) {
  .crdc_mirror_parquet("hf://datasets/civilytics/x@rel-1", "parquet", local,
                       list_files = function(...) "parquet/a/data_0.parquet",
                       download = download)
}

test_that("two mirrors at once do not touch each other's download (#48)", {
  local <- file.path(tempfile(), "rel-1", "parquet")
  outer_files <- NULL
  # A second mirror runs start to finish while the first is still downloading.
  download <- function(urls, destfiles) {
    write_files(urls, destfiles)
    mirror_once(local, write_files)
    outer_files <<- file.exists(destfiles)
  }
  expect_no_warning(out <- mirror_once(local, download))
  expect_true(all(outer_files))
  expect_equal(out, local)
  expect_true(file.exists(file.path(local, "a/data_0.parquet")))
  expect_equal(list.files(dirname(local)), "parquet")  # no staging folder left
})

test_that(".crdc_mirror_parquet stops when the move fails and no mirror exists (#48)", {
  local <- file.path(tempfile(), "rel-1", "parquet")
  # Nothing was downloaded, so there is no staging folder to move.
  expect_error(mirror_once(local, function(urls, destfiles) NULL), "Could not move")
  expect_false(dir.exists(local))
})

test_that("a failed mirror removes its staging folder (#48)", {
  local <- file.path(tempfile(), "rel-1", "parquet")
  download <- function(urls, destfiles) {
    write_files(urls, destfiles)
    stop("HTTP 503")
  }
  expect_error(mirror_once(local, download), "503")
  expect_length(list.files(dirname(local)), 0)
})

test_that("a read clears staging folders a killed run left, not recent ones (#48)", {
  cache <- withr::local_tempdir()
  withr::local_envvar(CRDC_CACHE = cache, CRDC_ARTIFACTS = "hf://datasets/civilytics/x@rel-1")
  # The mirror is already complete, so this read downloads nothing.
  local <- file.path(cache, "rel-1", "parquet")
  old <- paste0(local, ".partial-old")
  recent <- paste0(local, ".partial-recent")
  for (d in c(local, old, recent)) write_files(NULL, file.path(d, "a", "data_0.parquet"))
  Sys.setFileTime(old, Sys.time() - 2 * 24 * 60 * 60)
  expect_equal(crdc_path("parquet"), local)
  expect_true(file.exists(file.path(local, "a/data_0.parquet")))
  expect_false(dir.exists(old))
  expect_true(dir.exists(recent))
})

# A stand-in for curl::multi_download(). `rounds` holds, per call, the status of
# each file asked for: a number, or a string for a transfer that failed with that
# curl error (status 0). It records what each call asked for.
fake_fetch <- function(rounds) {
  asked <- list()
  fetch <- function(urls, destfiles, ...) {
    asked[[length(asked) + 1L]] <<- urls
    round <- rounds[[length(asked)]]
    status <- suppressWarnings(as.numeric(round))
    dropped <- is.na(status)
    for (f in destfiles) writeLines("body", f)
    data.frame(success = !dropped, status_code = ifelse(dropped, 0, status),
               error = ifelse(dropped, unlist(round), NA_character_))
  }
  list(fetch = fetch, asked = function() asked)
}

hf_dest <- function(n) file.path(tempfile(), paste0("data_", seq_len(n), ".parquet"))

test_that(".crdc_hf_download fetches again only the files that failed (#48)", {
  dest <- hf_dest(4)
  fake <- fake_fetch(list(list(200, 429, 503, "Connection reset by peer"), list(200, 200, 200)))
  expect_message(
    .crdc_hf_download(c("u1", "u2", "u3", "u4"), dest, base_wait = 0, fetch = fake$fetch),
    "3 of 4 downloads failed")
  expect_equal(fake$asked(), list(c("u1", "u2", "u3", "u4"), c("u2", "u3", "u4")))
  expect_true(all(file.exists(dest)))
})

test_that(".crdc_hf_download stops at once on an error a retry cannot fix (#48)", {
  for (case in list(list(404, "HTTP 404"), list(403, "HTTP 403"), list(401, "HTTP 401"),
                    list("Could not resolve host: huggingface.co", "Could not resolve host"),
                    # libcurl's wording for a refused connection differs by version
                    list("Failed to connect to huggingface.co port 443 after 5 ms: Couldn't connect to server",
                         "Failed to connect"),
                    list("Could not connect to server", "Could not connect"))) {
    dest <- hf_dest(2)
    fake <- fake_fetch(list(list(200, case[[1]])))
    expect_error(
      .crdc_hf_download(c("u1", "u2"), dest, base_wait = 0, fetch = fake$fetch),
      case[[2]])
    expect_length(fake$asked(), 1)
    expect_false(file.exists(dest[2]))  # an error page is never left as a shard
  }
})

test_that(".crdc_hf_download reports the status it gave up on (#48)", {
  fake <- fake_fetch(rep(list(list(503)), 3))
  err <- expect_error(
    suppressMessages(.crdc_hf_download("u1", hf_dest(1), tries = 3L, base_wait = 0,
                                       fetch = fake$fetch)),
    "HTTP 503")
  expect_no_match(conditionMessage(err), "429")
  expect_length(fake$asked(), 3)
})

test_that(".crdc_with_retry does not retry a 404 or 403 (#48)", {
  for (msg in c("HTTP 404 from https://x", "HTTP 403 from https://x", "HTTP 401 from https://x")) {
    calls <- 0L
    expect_error(
      .crdc_with_retry(function() { calls <<- calls + 1L; stop(msg) }, base_wait = 0), msg)
    expect_equal(calls, 1L)
  }
})

test_that(".crdc_with_retry still retries a 5xx (#48)", {
  calls <- 0L
  fn <- function() { calls <<- calls + 1L; if (calls < 2L) stop("HTTP 503 from https://x"); "ok" }
  expect_equal(suppressMessages(.crdc_with_retry(fn, base_wait = 0)), "ok")
})

# --- Model fits download whole or not at all (#53) --------------------------

model_rel <- "stages/models/unified_m4.qs2"
hf_base <- "hf://datasets/civilytics/x@rel-1"
model_cache <- function(cache) file.path(cache, "rel-1", model_rel)

test_that("an interrupted model download is not read as complete (#53)", {
  cache <- withr::local_tempdir()
  withr::local_envvar(CRDC_CACHE = cache, CRDC_ARTIFACTS = hf_base)
  local <- model_cache(cache)
  cut_off <- function(urls, destfiles) {
    writeLines("half a file", destfiles)
    stop("Timeout was reached")
  }
  expect_error(crdc_path(model_rel, download = cut_off), "Timeout")
  expect_length(list.files(dirname(local)), 0)

  # The next call downloads again, and returns the whole file.
  got <- NULL
  whole <- function(urls, destfiles) { got <<- urls; writeLines("whole", destfiles) }
  expect_equal(crdc_path(model_rel, download = whole), local)
  expect_equal(got, paste0("https://huggingface.co/datasets/civilytics/x/resolve/rel-1/", model_rel))
  expect_equal(readLines(local), "whole")
  expect_equal(list.files(dirname(local)), basename(local))
})

test_that("a cached model is returned without downloading (#53)", {
  cache <- withr::local_tempdir()
  withr::local_envvar(CRDC_CACHE = cache, CRDC_ARTIFACTS = hf_base)
  write_files(NULL, model_cache(cache))
  expect_equal(crdc_path(model_rel, download = function(...) stop("should not download")),
               model_cache(cache))
})

test_that("two downloads of one model at once both end with the whole file (#53)", {
  cache <- withr::local_tempdir()
  withr::local_envvar(CRDC_CACHE = cache, CRDC_ARTIFACTS = hf_base)
  whole <- function(urls, destfiles) writeLines("whole", destfiles)
  # A second download runs start to finish while the first is still going.
  outer <- function(urls, destfiles) {
    writeLines("half", destfiles)
    crdc_path(model_rel, download = whole)
    expect_equal(readLines(destfiles), "half")
    writeLines("whole", destfiles)
  }
  expect_no_warning(local <- crdc_path(model_rel, download = outer))
  expect_equal(readLines(local), "whole")
  expect_equal(list.files(dirname(local)), basename(local))
})
