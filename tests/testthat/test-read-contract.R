test_that("check_read_contract flags runtime store reads but ignores comments", {
  clean <- tempfile(fileext = ".qmd")
  writeLines(c("```{r}", "# old: targets::tar_read(x)",
               "y <- read_stage_df('stages/inputs/a.parquet')", "```"), clean)
  expect_equal(check_read_contract(clean), character(0))

  dirty <- tempfile(fileext = ".qmd")
  writeLines(c("z <- targets::tar_read(x)"), dirty)
  expect_equal(check_read_contract(dirty), dirty)
})

test_that("no in-scope doc reads the targets store at render time", {
  root <- file.path("..", "..")   # tests run with cwd = tests/testthat
  docs <- c("supplement.qmd", "social_media_posts.qmd",
            "annual_descriptives_template.qmd",
            "model_descriptives_template.qmd", "white_paper.qmd")
  paths <- file.path(root, docs)
  paths <- paths[file.exists(paths)]
  expect_equal(check_read_contract(paths), character(0))
})

test_that("check_report_release flags a pinned report that reads before pinning", {
  ok <- tempfile(fileext = ".qmd")
  writeLines(c("<!-- reads via crdc_path() -->", "```{r}", "source('R/crdc_path.R')",
               "crdc_use_report_release()", "x <- read_stage_df('stages/a.parquet')", "```"), ok)
  late <- tempfile(fileext = ".qmd")
  writeLines(c("x <- read_stage_df('stages/a.parquet')", "crdc_use_report_release()"), late)
  never <- tempfile(fileext = ".qmd")
  writeLines(c("h <- open_draws_view()"), never)
  commented <- tempfile(fileext = ".qmd")
  writeLines(c("# crdc_use_report_release()", "p <- crdc_path('parquet')"), commented)
  expect_equal(check_report_release(c(ok, late, never, commented)),
               c(late, never, commented))
})

test_that("the white paper, supplement and social posts read release 2025.1", {
  root <- file.path("..", "..")   # tests run with cwd = tests/testthat
  expect_equal(check_report_release(file.path(root, PINNED_REPORTS)), character(0))
})
