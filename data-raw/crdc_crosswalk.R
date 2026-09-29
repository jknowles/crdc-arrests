#!/usr/bin/env Rscript
# Rebuild the vendored CRDC -> NCES school crosswalk from OCR's Appendix Workbooks.
#
# The pipeline reads data/crdc_ncessch_crosswalk.csv and never the workbooks.
# Run this by hand when OCR publishes a new wave or corrects a workbook, then
# commit the CSV and its sources file together:
#
#   Rscript data-raw/crdc_crosswalk.R [dest_dir]    # default dest_dir: tmp/data
#
# Needs readxl, which is deliberately not in renv.lock (data-raw/ is in
# .renvignore). Waves with a crosswalk are listed in CRDC_CROSSWALK_WAVES.

if (!requireNamespace("readxl", quietly = TRUE)) {
  stop("Rebuilding the crosswalk needs readxl: install.packages(\"readxl\")")
}
source("R/funs.R")
source("R/crdc_waves.R")
source("R/crosswalk.R")

SHEET <- "K. CRDC and EDFacts Crosswalk"
OUT_CSV <- "data/crdc_ncessch_crosswalk.csv"
OUT_SOURCES <- "data/crdc_ncessch_crosswalk_sources.csv"

args <- commandArgs(trailingOnly = TRUE)
dest_dir <- if (length(args)) args[[1]] else "tmp/data"
waves <- crdc_waves(dest_dir)
waves <- waves[!is.na(waves$workbook_path), ]
missing <- waves$workbook_path[!file.exists(waves$workbook_path)]
if (length(missing)) stop("Appendix Workbook(s) not found: ", paste(missing, collapse = ", "))

read_appendix_k <- function(path, year_full) {
  x <- readxl::read_excel(path, sheet = SHEET, col_types = "text")
  id_col <- paste("NCES SCH", year_full)
  need <- c("COMBOKEY", id_col, "Matching Step")
  if (length(setdiff(need, names(x)))) {
    stop("Appendix K in ", path, " lacks: ", paste(setdiff(need, names(x)), collapse = ", "))
  }
  data.frame(COMBOKEY = x$COMBOKEY, ncessch = x[[id_col]],
             match_step = x[["Matching Step"]],
             comment = if ("Comment" %in% names(x)) x$Comment else NA_character_,
             source_year = year_full, stringsAsFactors = FALSE)
}

sheets <- Map(read_appendix_k, waves$workbook_path, waves$year_full)
xw <- build_crosswalk(sheets)  # drops rows OCR could not match to an NCES school

# An NCES ID more than one CRDC school maps to within a wave (OCR's "M:1 match":
# a school CRDC splits into units that CCD combines, or a program such as Head
# Start mapped onto its host school).
claims <- stats::ave(xw$COMBOKEY, xw$source_year, xw$ncessch, FUN = length)
xw$shared_ncessch <- as.integer(claims) > 1

# Only rows that change the join are vendored: a row whose NCES ID equals its
# COMBOKEY is a no-op, and unmatched rows were dropped above.
out <- xw[xw$COMBOKEY != xw$ncessch, ]
out <- out[order(out$source_year, out$COMBOKEY, decreasing = c(TRUE, FALSE),
                 method = "radix"), ]
dir.create(dirname(OUT_CSV), showWarnings = FALSE, recursive = TRUE)
utils::write.csv(out[, c("COMBOKEY", "ncessch", "source_year", "match_step",
                         "comment", "shared_ncessch")],
                 OUT_CSV, row.names = FALSE, na = "")

sources <- data.frame(
  source_year = waves$year_full,
  workbook = basename(waves$workbook_path),
  sheet = SHEET,
  sha256 = vapply(waves$workbook_path, cli::hash_file_sha256, character(1),
                  USE.NAMES = FALSE),
  rows_in_sheet = vapply(sheets, nrow, integer(1), USE.NAMES = FALSE),
  rows_vendored = vapply(waves$year_full, function(y) sum(out$source_year == y),
                         integer(1), USE.NAMES = FALSE),
  built_on = format(Sys.Date()),
  stringsAsFactors = FALSE)
utils::write.csv(sources, OUT_SOURCES, row.names = FALSE)

message("Wrote ", nrow(out), " rows to ", OUT_CSV, " and sources to ", OUT_SOURCES)
print(sources[, c("source_year", "rows_in_sheet", "rows_vendored")])
