# Release 2025.1 must answer exactly as it did before the API learned about
# releases. The baseline bodies in api/tests/baseline/2025.1/ were captured by
# api/tests/baseline/capture_baseline.R from the pre-release API, and matched the
# live crdc-api.civilytics.org responses when they were taken.
#
# Needs the published 2025.1 summary.duckdb (258 MB), so it runs only when
# CRDC_API_BASELINE_DIR names a directory holding it as 2025.1.duckdb:
#   curl -fL -o <dir>/2025.1.duckdb https://huggingface.co/datasets/civilytics/crdc-school-arrest-rates/resolve/civilytics-crdc-arrests-2025.1/summary.duckdb

baseline_dir <- file.path("..", "baseline")

# Every field the baseline had must come back unchanged. New fields are allowed:
# rows gain is_aggregate and the envelope gains meta.data_release.
expect_superset <- function(new, old, where) {
  if (is.list(old) && !is.null(names(old))) {
    for (k in names(old)) {
      expect_true(k %in% names(new), info = sprintf("%s: missing %s", where, k))
      expect_superset(new[[k]], old[[k]], paste0(where, "$", k))
    }
  } else if (is.list(old)) {
    expect_equal(length(new), length(old), info = where)
    for (i in seq_along(old)) expect_superset(new[[i]], old[[i]], sprintf("%s[[%d]]", where, i))
  } else {
    expect_identical(new, old, info = where)
  }
}

with_release <- function(path, release) {
  paste0(path, if (grepl("?", path, fixed = TRUE)) "&" else "?", "release=", release)
}

test_that("release=2025.1 reproduces every pre-release response", {
  skip_if_no_server_deps()
  dir <- Sys.getenv("CRDC_API_BASELINE_DIR")
  skip_if(!nzchar(dir) || !file.exists(file.path(dir, "2025.1.duckdb")),
          "CRDC_API_BASELINE_DIR does not hold 2025.1.duckdb")
  base <- start_api(8146L, list(RELEASES = "2025.1", API_DATA_DIR = normalizePath(dir)))

  paths <- read.csv(file.path(baseline_dir, "paths.csv"), stringsAsFactors = FALSE)
  for (i in seq_len(nrow(paths))) {
    p <- paths[i, ]
    captured <- jsonlite::fromJSON(file.path(baseline_dir, "2025.1", paste0(p$name, ".json")),
                                   simplifyVector = FALSE)
    # Pinned, and unpinned while 2025.1 is the only release loaded.
    for (path in c(with_release(p$path, "2025.1"), p$path)) {
      old <- captured
      resp <- get_raw(base, path)
      expect_equal(httr2::resp_status(resp), p$status, info = path)
      new <- httr2::resp_body_json(resp)

      if (p$name == "root") {
        # The release-tag string moved from meta.data_release to meta.release_tag;
        # meta.data_release is now the bare release id on every envelope.
        expect_equal(new$meta$release_tag, old$meta$data_release, info = path)
        old$meta$data_release <- NULL
      }
      if (p$name == "draws_al") {
        # The parquet location is now pinned to the release tag rather than main.
        pin <- function(x) sub("crdc-school-arrest-rates/",
                               "crdc-school-arrest-rates@civilytics-crdc-arrests-2025.1/",
                               x, fixed = TRUE)
        old$data$parquet_url <- pin(old$data$parquet_url)
        old$data$duckdb_sql <- pin(old$data$duckdb_sql)
      }
      expect_superset(new, old, paste(p$name, path))
      if (p$status == 200) expect_equal(new$meta$data_release, "2025.1", info = path)
    }
  }
})
