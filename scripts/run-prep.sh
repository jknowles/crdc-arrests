#!/usr/bin/env bash
# Prep phase: build every target upstream of the models. This runs on efron; the
# models, draws and published artifacts run on euler (#11). See AGENTS.md.
#
# tar_make(names = ...) builds the named targets and their upstream dependencies,
# and nothing downstream. The per-wave checks below (validate_mod_data_*,
# ccd_match_*, enroll_validation_*, incomplete_enroll_*) have no downstream
# target, so they are named explicitly or they never run. The prefixes cover
# every wave in crdc_waves() without listing wave suffixes here.
#
# Usage: scripts/run-prep.sh
#   CRDC_CORES   crew workers for the build (default 2 here; the pipeline default
#                is every physical core). A prep worker peaks near 4 GB (the CCD
#                fetch, the CRDC CSV reads). Six workers on efron, beside another
#                pipeline, crashed repeatedly on 2026-09-29, most likely from
#                running out of memory.
set -euo pipefail
cd "$(dirname "$0")/.."

# DEV_MODE raises the enrollment cap from 30 to 5000, so the prep data would not
# be the data the models are meant to see.
if [ -n "${CRDC_DEV_MODE:-}" ]; then
  echo "== unsetting CRDC_DEV_MODE (was '${CRDC_DEV_MODE}') for the prep build =="
  unset CRDC_DEV_MODE
fi
export CRDC_CORES="${CRDC_CORES:-2}"

echo "== prep build started $(date -Is) with CRDC_CORES=${CRDC_CORES} =="
Rscript -e '
targets::tar_make(
  names = c(
    combined_model_data, combined_sch_data, combined_dist_geo,
    three_year_data, recent_data, three_year_data_group, recent_data_group,
    district_dim, enroll_lookup, stage_crdc,
    tidyselect::starts_with("validate_mod_data_"),
    tidyselect::starts_with("ccd_match_"),
    tidyselect::starts_with("enroll_validation_"),
    tidyselect::starts_with("incomplete_enroll_")
  ),
  reporter = "timestamp"
)'
echo "== prep build finished $(date -Is) =="
