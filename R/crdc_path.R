#' Resolve a logical artifact path to a URI for native readers.
#'
#' Returns a STRING usable by DuckDB `read_parquet()`, `qs2::qs_read()`, or
#' `download.file()`. Big objects (draws parquet tree, unified-fit qs2) are cached
#' locally on first use; small objects resolve to the remote URI for direct
#' (range) reads. This resolves a path + caches — it does NOT read data.
CRDC_HF_DATASET <- "hf://datasets/civilytics/crdc-school-arrest-rates"

# The release the reports read. white_paper.qmd, supplement.qmd and
# social_media_posts.qmd describe 2025.1, the release the white paper was vetted
# against, whatever export/ holds. Re-pointing them is a deliberate change (#42).
REPORT_RELEASE <- "civilytics-crdc-arrests-2025.1"

crdc_artifacts_base <- function() {
  Sys.getenv("CRDC_ARTIFACTS", paste0(CRDC_HF_DATASET, "@", REPORT_RELEASE))
}

#' Point this R session's artifact reads at REPORT_RELEASE on Hugging Face.
#'
#' The pinned reports call this before their first read, so a render reads 2025.1
#' even when CRDC_ARTIFACTS names a local export/ that holds a newer build.
#' R/check_read_contract.R checks that they do.
crdc_use_report_release <- function() {
  base <- paste0(CRDC_HF_DATASET, "@", REPORT_RELEASE)
  Sys.setenv(CRDC_ARTIFACTS = base)
  invisible(base)
}

crdc_cache_dir <- function() {
  Sys.getenv("CRDC_CACHE", tools::R_user_dir("crdc-arrests", which = "cache"))
}

# Big objects to cache locally: the draws tree and the unified-fit qs2 files.
.crdc_is_big <- function(rel) {
  grepl("^parquet(/|$)", rel) || grepl("^stages/models/", rel)
}

# The revision an hf:// base names, or "main" when it names none.
.crdc_revision <- function(base) {
  m <- regmatches(base, regexec("@([^/]+)$", base))[[1]]
  if (length(m) == 2) m[2] else "main"
}

# Where a big object from a remote base is cached. Copies are kept per revision,
# so a file cached from one release is never served for another.
.crdc_cache_path <- function(base, rel) {
  file.path(crdc_cache_dir(), .crdc_revision(base), rel)
}

# Convert an hf:// dataset base (optionally "@revision") + rel to an https
# "resolve" URL for download.file().
.crdc_http <- function(base, rel) {
  hf <- .crdc_hf_parts(base)
  sprintf("https://huggingface.co/datasets/%s/resolve/%s/%s", hf$repo, hf$rev, rel)
}

# HuggingFace access token from the usual env vars ("" if none set). Treats an
# empty HF_TOKEN as absent so it falls through to HUGGING_FACE_HUB_TOKEN.
.crdc_hf_token <- function() {
  tok <- Sys.getenv("HF_TOKEN", "")
  if (!nzchar(tok)) tok <- Sys.getenv("HUGGING_FACE_HUB_TOKEN", "")
  tok
}

# Authenticate a DuckDB httpfs connection to HuggingFace when a token is present,
# so hf:// reads/writes use the (much higher) authenticated rate limit instead of
# the low anonymous one.
# No-op when no token is set; tolerant of older DuckDB without the hf secret type.
.crdc_hf_auth <- function(con) {
  token <- .crdc_hf_token()
  if (nzchar(token)) {
    try(DBI::dbExecute(con, sprintf(
      "CREATE OR REPLACE SECRET crdc_hf (TYPE huggingface, TOKEN '%s')",
      gsub("'", "''", token))), silent = TRUE)
  }
  invisible(con)
}

# Run fn(), retrying on transient HuggingFace rate-limit / HTTP errors with
# exponential backoff. Re-raises non-retryable errors immediately and the last
# error after exhausting attempts. Of the HTTP errors, only 429 and 5xx are
# retried: a 404 (bad revision) or 403 (private repo) fails the same way each time.
.crdc_with_retry <- function(fn, tries = 5L, base_wait = 2) {
  for (i in seq_len(tries)) {
    out <- tryCatch(fn(), error = function(e) e)
    if (!inherits(out, "error")) return(out)
    msg <- conditionMessage(out)
    retryable <- grepl("\\b429\\b|rate.?limit|HTTP 5[0-9][0-9]|timeout|temporar",
                       msg, ignore.case = TRUE)
    if (!retryable || i == tries) stop(out)
    wait <- base_wait * 2^(i - 1L)
    message(sprintf("HF request failed (attempt %d/%d): %s\n  retrying in %ds...",
                    i, tries, msg, wait))
    Sys.sleep(wait)
  }
}

# Split an hf:// dataset base into its repo and revision ("main" when it names none).
.crdc_hf_parts <- function(base) {
  m <- regmatches(base, regexec("^hf://datasets/(.+?)(?:@([^/]+))?$", base))[[1]]
  list(repo = m[2], rev = if (length(m) >= 3 && nzchar(m[3])) m[3] else "main")
}

# GET a Hugging Face URL with HF_TOKEN when one is set, retrying 429s. Returns the
# body as text and the response headers as a named list.
.crdc_hf_get <- function(url) {
  h <- curl::new_handle()
  token <- .crdc_hf_token()
  if (nzchar(token)) curl::handle_setheaders(h, Authorization = paste("Bearer", token))
  res <- .crdc_with_retry(function() {
    r <- curl::curl_fetch_memory(url, handle = h)
    if (r$status_code >= 400) stop(sprintf("HTTP %d from %s", r$status_code, url))
    r
  })
  list(body = rawToChar(res$content), headers = curl::parse_headers_list(res$headers))
}

# The next page a paged HF API response links to, or NULL on the last page.
.crdc_next_link <- function(headers) {
  link <- headers[tolower(names(headers)) == "link"]
  if (!length(link)) return(NULL)
  m <- regmatches(link[[1]], regexec('<([^>]+)>;\\s*rel="next"', link[[1]]))[[1]]
  if (length(m) == 2) m[2] else NULL
}

# Every file under `dir` at one revision of an HF dataset, from the tree API. It
# returns 1,000 entries a page, so the 2025.1 draws tree lists in two calls; a
# DuckDB glob over the same tree lists each hive partition separately, about
# 1,800 calls, and runs past HF's API quota (#42).
.crdc_hf_list <- function(repo, rev, dir, fetch = .crdc_hf_get) {
  url <- sprintf(
    "https://huggingface.co/api/datasets/%s/tree/%s/%s?recursive=true&expand=false",
    repo, rev, dir)
  files <- character(0)
  while (!is.null(url)) {
    res <- fetch(url)
    entries <- jsonlite::fromJSON(res$body, simplifyVector = FALSE)
    is_file <- vapply(entries, function(e) identical(e$type, "file"), logical(1))
    files <- c(files, vapply(entries[is_file], function(e) e$path, character(1)))
    url <- .crdc_next_link(res$headers)
  }
  files
}

# Which failed downloads are worth fetching again: 429, 5xx, and connections that
# dropped. A connection that was never made (offline, or a bad host) is not.
.crdc_download_retryable <- function(res) {
  unreachable <- grepl("Could not (resolve|connect)|Couldn't connect|Failed to connect",
                       res$error)
  res$status_code == 429 | res$status_code >= 500 |
    (!res$success & res$status_code < 400 & !unreachable)
}

# The distinct reasons in a set of failed downloads, e.g. "HTTP 404, HTTP 503".
.crdc_download_reasons <- function(res) {
  reason <- ifelse(res$status_code >= 400, paste("HTTP", res$status_code), res$error)
  paste(unique(reason), collapse = ", ")
}

# Download `urls` to `destfiles` in parallel, with HF_TOKEN when one is set.
# Resolve URLs count against HF's download quota, not the API quota. Files that
# fail for a passing reason are fetched again with backoff. The call stops at once
# on an error a retry cannot fix, and after `tries` attempts otherwise. `fetch` is
# an argument so the tests can run offline.
.crdc_hf_download <- function(urls, destfiles, tries = 5L, base_wait = 2,
                              fetch = curl::multi_download) {
  for (d in unique(dirname(destfiles))) dir.create(d, recursive = TRUE, showWarnings = FALSE)
  token <- .crdc_hf_token()
  opts  <- if (nzchar(token)) list(httpheader = paste("Authorization: Bearer", token)) else list()
  todo  <- seq_along(urls)
  for (i in seq_len(tries)) {
    res <- do.call(fetch, c(list(urls[todo], destfiles[todo], progress = FALSE), opts))
    failed <- !res$success | res$status_code >= 400
    unlink(destfiles[todo][failed])
    todo <- todo[failed]
    if (!length(todo)) return(invisible(destfiles))
    res <- res[failed, ]
    permanent <- !.crdc_download_retryable(res)
    if (any(permanent)) {
      stop(sprintf("%d of %d downloads failed (%s), e.g. %s", sum(permanent), length(urls),
                   .crdc_download_reasons(res[permanent, ]), urls[todo[permanent][1]]))
    }
    if (i < tries) {
      wait <- base_wait * 2^(i - 1L)
      message(sprintf("%d of %d downloads failed (%s); retrying in %ds...",
                      length(todo), length(urls), .crdc_download_reasons(res), wait))
      Sys.sleep(wait)
    }
  }
  stop(sprintf("%d of %d downloads still failing after %d attempts (%s), e.g. %s",
               length(todo), length(urls), tries, .crdc_download_reasons(res), urls[todo[1]]))
}

# How old a staging folder must be before another mirror may delete it. Far longer
# than a mirror takes, so one still in progress is never touched.
.CRDC_STALE_STAGING_SECS <- 24 * 60 * 60

# Delete staging folders left by runs that were killed before they could clean up.
.crdc_clear_stale_staging <- function(local) {
  siblings <- list.files(dirname(local), full.names = TRUE)
  staging  <- siblings[startsWith(basename(siblings), paste0(basename(local), ".partial"))]
  age <- as.numeric(difftime(Sys.time(), file.mtime(staging), units = "secs"))
  unlink(staging[!is.na(age) & age > .CRDC_STALE_STAGING_SECS], recursive = TRUE)
}

# Put a cached file or folder at `local` by having `fill` write it to a staging path
# first, then moving the finished copy into place, so an interrupted download is
# never read as complete. Each call stages separately, because tar_make() can render
# two reports at once and both then want the same artifact. Whichever finishes second
# uses the copy already at `local`, or replaces it with an identical one.
.crdc_stage_into <- function(local, fill) {
  dir.create(dirname(local), recursive = TRUE, showWarnings = FALSE)
  staging <- tempfile(paste0(basename(local), ".partial-"), tmpdir = dirname(local))
  on.exit(unlink(staging, recursive = TRUE), add = TRUE)
  fill(staging)
  moved <- suppressWarnings(file.rename(staging, local))
  if (!moved && !file.exists(local)) stop("Could not move the download into ", local, ".")
  invisible(local)
}

# Mirror an HF dataset folder (the draws tree) to `local` once: list it, then
# download each file.
.crdc_mirror_parquet <- function(base, rel, local, list_files = .crdc_hf_list,
                                 download = .crdc_hf_download) {
  hf <- .crdc_hf_parts(base)
  files <- list_files(hf$repo, hf$rev, rel)
  if (!length(files)) stop("No files under ", rel, " at ", base, ".")
  .crdc_stage_into(local, function(staging) {
    download(.crdc_http(base, files), file.path(staging, substring(files, nchar(rel) + 2)))
  })
}

# Mirror the draws tree from a non-HF base (s3://) with a DuckDB COPY.
.crdc_copy_parquet <- function(remote, local) {
  drv <- duckdb::duckdb(); con <- DBI::dbConnect(drv)
  on.exit({DBI::dbDisconnect(con, shutdown = TRUE); duckdb::duckdb_shutdown(drv)})
  DBI::dbExecute(con, "INSTALL httpfs; LOAD httpfs;")
  copy_sql <- sprintf(
    "COPY (SELECT * FROM read_parquet('%s/**/*.parquet', hive_partitioning=true))
       TO '%s' (FORMAT parquet, PARTITION_BY (model_id, YEAR, LEA_STATE), OVERWRITE_OR_IGNORE)",
    remote, local)
  .crdc_with_retry(function() DBI::dbExecute(con, copy_sql))
  invisible(local)
}

# `download` fetches one model fit; it is an argument so the tests can run offline.
crdc_path <- function(rel, download = .crdc_hf_download) {
  base <- crdc_artifacts_base()
  # Local base: return the file path directly (no network, no cache).
  if (!grepl("^(hf://|https://|s3://)", base)) {
    return(file.path(base, rel))
  }
  # Remote small object: direct read against the remote URI (DuckDB reads hf://).
  if (!.crdc_is_big(rel)) {
    return(paste0(base, "/", rel))
  }
  # Remote big object: ensure cached, return local path.
  local <- .crdc_cache_path(base, rel)
  # Before the cache check, so leftovers go even when the mirror is complete.
  .crdc_clear_stale_staging(local)
  if (file.exists(local) || dir.exists(local)) return(local)
  dir.create(dirname(local), recursive = TRUE, showWarnings = FALSE)
  if (grepl("^parquet(/|$)", rel)) {
    if (grepl("^hf://datasets/", base)) .crdc_mirror_parquet(base, rel, local)
    else .crdc_copy_parquet(paste0(base, "/", rel), local)
  } else {
    # Not download.file(): it gives up after getOption("timeout"), 60 seconds by
    # default, and these files run to several gigabytes (#53).
    .crdc_stage_into(local, function(staging) download(.crdc_http(base, rel), staging))
  }
  local
}
