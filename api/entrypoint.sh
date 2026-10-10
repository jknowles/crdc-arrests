#!/usr/bin/env bash
set -euo pipefail

# One summary DB per release, each from its own Hugging Face tag (RELEASES +
# DATA_URL_TEMPLATE). Without RELEASES, fall back to the single DB at
# API_DB_PATH, fetched from DATA_URL.
if [ -n "${RELEASES:-}" ]; then
  /app/fetch-releases.sh
else
  mkdir -p "$(dirname "$API_DB_PATH")"
  if [ ! -f "$API_DB_PATH" ]; then
    if [ -z "${DATA_URL:-}" ]; then
      echo "ERROR: RELEASES unset, API_DB missing and DATA_URL unset." >&2; exit 1
    fi
    echo "Fetching summary DB ..."
    curl -fSL "$DATA_URL" -o "$API_DB_PATH"
  fi
fi

exec Rscript -e "plumber::pr_run(plumber::pr('plumber.R'), host='0.0.0.0', port=as.integer(Sys.getenv('PORT','8000')))"
