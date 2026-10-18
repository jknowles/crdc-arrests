#' Standalone-render read-contract guard.
#'
#' Returns the docs that violate the contract: any RUNTIME reference to the
#' targets store (tar_read / tar_load / tar_read_raw) or the raw 69 GB draws DB.
#' Full-line comments are ignored (they don't execute), so historical commented
#' `# targets::tar_read(...)` notes don't trip the check.
check_read_contract <- function(docs) {
  bad <- "tar_read|tar_load|tar_read_raw|crdc_arrests\\.duckdb"
  is_bad <- function(f) {
    lines <- readLines(f, warn = FALSE)
    code  <- lines[!grepl("^\\s*#", lines)]   # drop full-line comments
    any(grepl(bad, code))
  }
  Filter(is_bad, docs)
}

#' The reports pinned to REPORT_RELEASE (R/crdc_path.R).
PINNED_REPORTS <- c("white_paper.qmd", "supplement.qmd", "social_media_posts.qmd")

#' Returns the pinned reports that read an artifact before calling
#' crdc_use_report_release(), or never call it (#42). Without the call they read
#' whatever CRDC_ARTIFACTS names, which can be a local export/ holding the latest
#' build rather than the release the reports describe. Full-line comments are
#' ignored; a read is a call that loads an artifact.
check_report_release <- function(docs) {
  read <- "read_stage_df\\(|open_draws_view\\(|crdc_cached_path\\(|crdc_path\\(\\s*[\"']"
  unpinned <- function(f) {
    lines <- readLines(f, warn = FALSE)
    code  <- lines[!grepl("^\\s*#", lines)]
    pin   <- which(grepl("crdc_use_report_release\\(", code))
    reads <- which(grepl(read, code))
    !length(pin) || (length(reads) && min(reads) < min(pin))
  }
  Filter(unpinned, docs)
}
