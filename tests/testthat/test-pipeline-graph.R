# posterior_db rewrites the draws DB but returns the same small value every run,
# so a target that depends on posterior_db alone is skipped after a rebuild and
# keeps serving the old draws (#33). Readers of the draws DB go through draws_db,
# a file target, whose hash changes whenever the DB is rewritten.

pipeline_script <- function(fit_value) {
  targets::tar_script({
    list(
      targets::tar_target(fit, FIT_VALUE),
      # Stands in for posterior_db: writes the DB, returns a constant.
      targets::tar_target(writer, {
        writeLines(as.character(fit), "draws.txt")
        "constant"
      }),
      targets::tar_target(draws_db, { writer; "draws.txt" }, format = "file"),
      targets::tar_target(via_file, readLines(draws_db)),
      targets::tar_target(via_writer, { writer; readLines("draws.txt") })
    )
  }, ask = FALSE)
  # tar_script() quotes its code, so the fit value is substituted afterwards.
  script <- readLines("_targets.R")
  writeLines(sub("FIT_VALUE", fit_value, script, fixed = TRUE), "_targets.R")
}

test_that("a rewritten draws file re-runs the readers that depend on it", {
  skip_if_not_installed("targets")
  targets::tar_dir({
    pipeline_script("1L")
    targets::tar_make(callr_function = NULL, reporter = "silent")
    pipeline_script("2L")
    targets::tar_make(callr_function = NULL, reporter = "silent")

    expect_equal(targets::tar_read(via_file), "2")
    # The pattern #33 replaced: skipped, so it still holds the first fit's value.
    expect_equal(targets::tar_read(via_writer), "1")
  })
})

test_that("api_db and draws_parquet read the draws DB through the draws_db file target", {
  for (pkg in c("targets", "tarchetypes", "crew", "dplyr", "tibble")) {
    skip_if_not_installed(pkg)
  }
  root <- normalizePath(file.path("..", ".."))
  owd <- setwd(root)
  on.exit(setwd(owd))

  manifest <- targets::tar_manifest(fields = c(name, command, format))
  edges <- targets::tar_network(targets_only = TRUE, reporter = "silent")$edges

  expect_equal(manifest$format[manifest$name == "draws_db"], "file")
  expect_true(any(edges$from == "posterior_db" & edges$to == "draws_db"))
  for (reader in c("api_db", "draws_parquet")) {
    expect_true(any(edges$from == "draws_db" & edges$to == reader), info = reader)
    expect_false(any(edges$from == "posterior_db" & edges$to == reader), info = reader)
    expect_false(grepl("crdc_arrests.duckdb", manifest$command[manifest$name == reader],
                       fixed = TRUE), info = reader)
  }
})
