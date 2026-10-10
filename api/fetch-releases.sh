#!/usr/bin/env bash
# Fetch each release's summary DB into $API_DATA_DIR/{release}.duckdb.
#
#   RELEASES           comma-separated release ids, e.g. "2025.1,2026.1"
#   DATA_URL_TEMPLATE  URL with a {release} placeholder, e.g. the Hugging Face
#                      resolve URL for civilytics-crdc-arrests-{release}
#   API_DATA_DIR       where the DBs go (default /app/data)
#
# A DB already on disk is kept. Each download lands in a temporary file first,
# so a failed fetch never leaves a partial DB where the API would open it.
set -euo pipefail

: "${RELEASES:?RELEASES is unset}"
: "${DATA_URL_TEMPLATE:?DATA_URL_TEMPLATE is unset}"
API_DATA_DIR="${API_DATA_DIR:-/app/data}"

if [[ "$DATA_URL_TEMPLATE" != *"{release}"* ]]; then
  echo "ERROR: DATA_URL_TEMPLATE has no {release} placeholder." >&2; exit 1
fi

mkdir -p "$API_DATA_DIR"
IFS=',' read -ra ids <<< "$RELEASES"
for raw in "${ids[@]}"; do
  id="$(echo "$raw" | tr -d '[:space:]')"
  [ -n "$id" ] || continue
  dest="$API_DATA_DIR/$id.duckdb"
  if [ -f "$dest" ]; then
    echo "Release $id: already at $dest"
    continue
  fi
  url="${DATA_URL_TEMPLATE//\{release\}/$id}"
  echo "Release $id: fetching $url"
  tmp="$dest.partial"
  if ! curl -fsSL "$url" -o "$tmp"; then
    rm -f "$tmp"
    echo "ERROR: could not fetch release $id from $url" >&2; exit 1
  fi
  mv "$tmp" "$dest"
done
