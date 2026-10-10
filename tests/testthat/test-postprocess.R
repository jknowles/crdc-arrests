# process_all_targets() writes the draws DB that api_db and draws_parquet read.
# A fitted brmsfit is too heavy for a test, so these source R/postprocess.R into
# a local environment that supplies a stand-in add_predicted_draws(); the
# file's library(tidybayes) is skipped because nothing else in it needs tidybayes.

source_postprocess <- function(env = new.env(parent = globalenv())) {
  # eval() runs only this repository's own R/postprocess.R, parsed here.
  exprs <- parse(file.path("..", "..", "R", "postprocess.R"))
  for (x in exprs) {
    if (identical(x, quote(library(tidybayes)))) next
    eval(x, env)
  }
  # One row per input row and draw, with tidybayes' column names.
  env$add_predicted_draws <- function(newdata, object, ndraws) {
    out <- newdata[rep(seq_len(nrow(newdata)), each = ndraws), , drop = FALSE]
    out$.draw <- rep(seq_len(ndraws), times = nrow(newdata))
    out$.prediction <- 1L
    out
  }
  env
}

fake_brmsfit <- function(n_lea = 3) {
  structure(list(
    data = data.frame(LEAID = sprintf("01%05d", seq_len(n_lea)), LEA_STATE = "AL",
                      YEAR = "23-24", RACE = "BL", SEX = "M",
                      stringsAsFactors = FALSE),
    id = NULL), class = "brmsfit")
}

read_draws_db <- function(path, sql) {
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path, read_only = TRUE)
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbGetQuery(con, sql)
}

test_that("process_all_targets writes every model's draws and no indexes", {
  skip_if_not_installed("dplyr")
  e <- source_postprocess()
  path <- tempfile(fileext = ".duckdb")
  on.exit(unlink(path))

  capture.output(e$process_all_targets(
    model_objects = list(m_a = fake_brmsfit(), m_b = fake_brmsfit()),
    recent_year = "23-24", ndraws = 4, db_path = path))

  n <- read_draws_db(path, "SELECT model_id, COUNT(*) AS n FROM predicted_draws
                            GROUP BY model_id ORDER BY model_id")
  expect_equal(n$model_id, c("m_a", "m_b"))
  expect_equal(n$n, c(12, 12))
  expect_equal(nrow(read_draws_db(path, "SELECT * FROM duckdb_indexes()")), 0L)
})

test_that("process_all_targets replaces an existing draws DB and its indexes", {
  skip_if_not_installed("dplyr")
  e <- source_postprocess()
  path <- tempfile(fileext = ".duckdb")
  on.exit(unlink(path))

  # A DB laid out like the 2025.1 build: old draws plus the five indexes.
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
  DBI::dbWriteTable(con, "predicted_draws", data.frame(
    LEAID = "9999999", LEA_STATE = "ZZ", YEAR = "21-22", RACE = "WH", SEX = "F",
    pred = 0L, draw_id = 1:5, model_id = "old", subgroup_id = "old",
    batch_num = 1L))
  for (sql in c(
    "CREATE INDEX idx_composite_key ON predicted_draws (LEAID, LEA_STATE, YEAR, RACE, SEX)",
    "CREATE INDEX idx_model_subgroup ON predicted_draws (model_id, subgroup_id)",
    "CREATE INDEX idx_demographics ON predicted_draws (RACE, SEX)",
    "CREATE INDEX idx_draw ON predicted_draws (draw_id)",
    "CREATE INDEX idx_prediction ON predicted_draws (pred)")) {
    DBI::dbExecute(con, sql)
  }
  DBI::dbDisconnect(con, shutdown = TRUE)

  capture.output(e$process_all_targets(
    model_objects = list(m_a = fake_brmsfit()),
    recent_year = "23-24", ndraws = 2, db_path = path))

  expect_equal(read_draws_db(path, "SELECT DISTINCT model_id FROM predicted_draws")$model_id,
               "m_a")
  expect_equal(nrow(read_draws_db(path, "SELECT * FROM duckdb_indexes()")), 0L)
})

test_that("process_all_targets opens the DB with the given DuckDB bounds", {
  skip_if_not_installed("dplyr")
  e <- source_postprocess()
  path <- tempfile(fileext = ".duckdb")
  spill_base <- tempfile("spill")
  on.exit(unlink(c(path, spill_base), recursive = TRUE))

  seen <- NULL
  e$open_draws_con <- function(db_path, read_only, memory_limit, threads, temp_dir) {
    h <- open_draws_con(db_path, read_only = read_only, memory_limit = memory_limit,
                        threads = threads, temp_dir = temp_dir)
    seen <<- DBI::dbGetQuery(h$con, "SELECT
        current_setting('memory_limit') AS mem,
        current_setting('threads') AS thr,
        current_setting('temp_directory') AS tmp")
    h
  }

  capture.output(e$process_all_targets(
    model_objects = list(m_a = fake_brmsfit()),
    recent_year = "23-24", ndraws = 2, db_path = path,
    memory_limit = "2GB", threads = 2, temp_dir = spill_base))

  expect_match(seen$mem, "^1\\.[0-9]+ GiB$")  # DuckDB reports 2 GB as 1.8 GiB
  expect_equal(as.integer(seen$thr), 2L)
  expect_true(startsWith(seen$tmp, spill_base))
  # The per-run spill directory is removed once the DB is closed.
  expect_length(list.files(spill_base), 0L)
})
