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
# error after exhausting attempts.
.crdc_with_retry <- function(fn, tries = 5L, base_wait = 2) {
  for (i in seq_len(tries)) {
    out <- tryCatch(fn(), error = function(e) e)
    if (!inherits(out, "error")) return(out)
    msg <- conditionMessage(out)
    retryable <- grepl("429|rate.?limit|HTTP (4|5)[0-9][0-9]|timeout|temporar",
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

# Download `urls` to `destfiles` in parallel, with HF_TOKEN when one is set.
# Resolve URLs count against HF's download quota, not the API quota. Files that
# fail are fetched again with backoff; the call stops if any still fail.
.crdc_hf_download <- function(urls, destfiles, tries = 5L, base_wait = 2) {
  for (d in unique(dirname(destfiles))) dir.create(d, recursive = TRUE, showWarnings = FALSE)
  token <- .crdc_hf_token()
  opts  <- if (nzchar(token)) list(httpheader = paste("Authorization: Bearer", token)) else list()
  todo  <- seq_along(urls)
  for (i in seq_len(tries)) {
    res <- do.call(curl::multi_download,
                   c(list(urls[todo], destfiles[todo], progress = FALSE), opts))
    failed <- !res$success | res$status_code >= 400
    unlink(destfiles[todo][failed])
    todo <- todo[failed]
    if (!length(todo)) return(invisible(destfiles))
    if (i < tries) {
      message(sprintf("%d of %d downloads failed (HTTP %s); retrying in %ds...",
                      length(todo), length(urls),
                      paste(unique(res$status_code[failed]), collapse = ", "),
                      base_wait * 2^(i - 1L)))
      Sys.sleep(base_wait * 2^(i - 1L))
    }
  }
  stop(sprintf("HTTP 429 or other errors: %d of %d downloads still failing, e.g. %s",
               length(todo), length(urls), urls[todo[1]]))
}

# Mirror an HF dataset folder (the draws tree) to `local` once: list it, download
# each file, then move the finished copy into place. A failed mirror leaves only
# the `.partial` staging folder, which the next attempt clears, so it is never
# read as a complete cache.
.crdc_mirror_parquet <- function(base, rel, local, list_files = .crdc_hf_list,
                                 download = .crdc_hf_download) {
  hf <- .crdc_hf_parts(base)
  files <- list_files(hf$repo, hf$rev, rel)
  if (!length(files)) stop("No files under ", rel, " at ", base, ".")
  staging <- paste0(local, ".partial")
  unlink(staging, recursive = TRUE)
  download(.crdc_http(base, files), file.path(staging, substring(files, nchar(rel) + 2)))
  if (!file.rename(staging, local)) stop("Could not move the mirror into ", local, ".")
  invisible(local)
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

crdc_path <- function(rel) {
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
  if (file.exists(local) || dir.exists(local)) return(local)
  dir.create(dirname(local), recursive = TRUE, showWarnings = FALSE)
  if (grepl("^parquet(/|$)", rel)) {
    if (grepl("^hf://datasets/", base)) .crdc_mirror_parquet(base, rel, local)
    else .crdc_copy_parquet(paste0(base, "/", rel), local)
  } else {
    url   <- .crdc_http(base, rel)
    token <- .crdc_hf_token()
    hdrs  <- if (nzchar(token)) c(Authorization = paste("Bearer", token)) else NULL
    .crdc_with_retry(function()
      utils::download.file(url, local, mode = "wb", quiet = TRUE, headers = hdrs))
  }
  local
}
