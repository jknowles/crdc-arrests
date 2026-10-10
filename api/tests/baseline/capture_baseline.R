#!/usr/bin/env Rscript
# Capture pre-vintage API responses for release 2025.1, so the release-aware API
# can be checked against them (api/tests/testthat/test-baseline-2025.1.R).
#
# Usage, from the repository root:
#   Rscript api/tests/baseline/capture_baseline.R <api_dir> <db_path> <out_dir> [live_base]
#
# <api_dir> is a copy of api/ from before the release parameter existed, and
# <db_path> is release 2025.1's summary.duckdb from its Hugging Face tag. When
# live_base is given (https://crdc-api.civilytics.org), the same paths are also
# fetched there and the script fails unless every live body matches the local one.
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) >= 3)
api_dir <- normalizePath(args[[1]]); db <- normalizePath(args[[2]])
out_dir <- args[[3]]; live <- if (length(args) >= 4) args[[4]] else NULL
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

paths <- read.csv("api/tests/baseline/paths.csv", stringsAsFactors = FALSE)

port <- 8191L
rp <- callr::r_bg(function(db, port, api_dir) {
  setwd(api_dir); Sys.setenv(API_DB_PATH = db)
  plumber::pr_run(plumber::pr("plumber.R"), host = "127.0.0.1", port = port)
}, args = list(db = db, port = port, api_dir = api_dir))
on.exit(rp$kill())

get_body <- function(url) {
  req <- httr2::req_error(httr2::request(url), is_error = function(resp) FALSE)
  resp <- httr2::req_perform(req)
  list(status = httr2::resp_status(resp), body = httr2::resp_body_string(resp))
}

local_base <- sprintf("http://127.0.0.1:%d", port)
for (i in 1:100) {
  ok <- tryCatch(get_body(paste0(local_base, "/api/v1/health"))$status == 200,
                 error = function(e) FALSE)
  if (ok) break
  Sys.sleep(0.2)
}
stopifnot(ok)

mismatch <- 0L
for (i in seq_len(nrow(paths))) {
  p <- paths[i, ]
  got <- get_body(paste0(local_base, p$path))
  stopifnot(got$status == p$status)
  writeLines(got$body, file.path(out_dir, paste0(p$name, ".json")))
  if (!is.null(live)) {
    lv <- get_body(paste0(live, p$path))
    same <- lv$status == got$status &&
      identical(jsonlite::fromJSON(lv$body, simplifyVector = FALSE),
                jsonlite::fromJSON(got$body, simplifyVector = FALSE))
    message(sprintf("%-28s local %d  live %d  %s", p$name, got$status, lv$status,
                    if (same) "match" else "DIFFERENT"))
    if (!same) mismatch <- mismatch + 1L
  }
}
if (mismatch > 0) stop(mismatch, " live response(s) differ from the local capture.")
message("Captured ", nrow(paths), " responses into ", out_dir)
