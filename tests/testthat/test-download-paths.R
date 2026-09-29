test_that("crdc_expected_paths matches the canonical _targets.R contract", {
  # The literal path contract. crdc_waves(), which _targets.R maps over, builds
  # its paths from crdc_expected_paths(), so this test pins what the pipeline reads.
  expected <- list(
    "2023-24" = list(
      enrollment_path = "tmp/data/2023-24-crdc-data/SCH/Enrollment.csv",
      le_path         = "tmp/data/2023-24-crdc-data/SCH/Referrals and Arrests.csv"),
    "2021-22" = list(
      enrollment_path = "tmp/data/2021-22-crdc-data/SCH/Enrollment.csv",
      le_path         = "tmp/data/2021-22-crdc-data/SCH/Referrals and Arrests.csv"),
    "2017-18" = list(
      enrollment_path = "tmp/data/2017-18-crdc-data-corrected-05242021/2017-18 Public-Use Files/Data/SCH/CRDC/CSV/Enrollment.csv",
      le_path         = "tmp/data/2017-18-crdc-data-corrected-05242021/2017-18 Public-Use Files/Data/SCH/CRDC/CSV/Referrals and Arrests.csv"),
    "2015-16" = list(
      enrollment_path = "tmp/data/2015-16-crdc-data/Data Files and Layouts/CRDC 2015-16 School Data.csv",
      le_path         = "tmp/data/2015-16-crdc-data/Data Files and Layouts/CRDC 2015-16 School Data.csv")
  )
  for (y in names(expected)) {
    got <- crdc_expected_paths(y, dest_dir = "tmp/data")
    expect_equal(got$enrollment_path, expected[[y]]$enrollment_path, info = y)
    expect_equal(got$le_path,         expected[[y]]$le_path,         info = y)
  }
})

test_that("crdc_expected_paths rejects unknown years", {
  expect_error(crdc_expected_paths("2099-00"), "Year must be one of")
})

test_that("download_crdc_data computes the contract paths without downloading", {
  # Pre-create each year's extract dir so extraction short-circuits (existing
  # dir + no zip_file => function falls through to path computation). The temp
  # dirs have no CSVs, so the function emits "file not found" warnings — expected
  # here; we are only checking that returned paths match the canonical contract.
  year_dirs <- c("2023-24" = "2023-24-crdc-data",
                 "2021-22" = "2021-22-crdc-data",
                 "2017-18" = "2017-18-crdc-data-corrected-05242021",
                 "2015-16" = "2015-16-crdc-data")
  for (y in names(year_dirs)) {
    dest <- tempfile("crdc_dest_")
    dir.create(file.path(dest, year_dirs[[y]]), recursive = TRUE)
    res <- suppressWarnings(suppressMessages(
      download_crdc_data(year = y, dest_dir = dest)))
    exp <- crdc_expected_paths(y, dest_dir = dest)
    expect_equal(res$enrollment_path, exp$enrollment_path, info = y)
    expect_equal(res$le_path, exp$le_path, info = y)
  }
})
