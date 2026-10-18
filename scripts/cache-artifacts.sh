#!/usr/bin/env bash
# Prime the local crdc_path() cache with the BIG public artifacts (the draws
# parquet tree and the unified-model qs2 fits) so subsequent renders avoid
# multi-gigabyte re-downloads. Small stage artifacts are read directly from HF.
#
# Primes release 2025.1, the release the reports read (crdc_use_report_release(),
# #42), into CRDC_CACHE (default: tools::R_user_dir("crdc-arrests","cache")), one
# folder per release.
set -euo pipefail
cd "$(dirname "$0")/.."

Rscript -e '
source("R/crdc_path.R")
crdc_use_report_release()
cat("base :", crdc_artifacts_base(), "\n")
cat("cache:", crdc_cache_dir(), "\n")
invisible(crdc_path("parquet"))                                   # mirror draws tree
for (m in c("m1","m2","m3","m4","m5"))
  invisible(crdc_path(sprintf("stages/models/unified_%s.qs2", m))) # fetch unified fits
cat("cache primed.\n")
'
