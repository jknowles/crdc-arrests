# Aggregate rows (New York City's citywide 3620580) are built draw-wise from
# their child districts' draws, never modeled, and never by summing summaries.

# Two NYC child districts and one ordinary district. Per-draw city totals are
# 10, 10, 2, so the citywide median is 10, while the children's medians sum to 2.
agg_fixture_draws <- function() {
  row <- function(leaid, state, pred, model = "unified_m2_mod")
    data.frame(LEAID = leaid, LEA_STATE = state, YEAR = "23-24", RACE = "BL",
               SEX = "M", pred = as.integer(pred), draw_id = seq_along(pred),
               model_id = model, subgroup_id = model, stringsAsFactors = FALSE)
  rbind(row("3600077", "NY", c(0, 10, 1)),
        row("3600087", "NY", c(10, 0, 1)),
        row("0100005", "AL", c(4, 5, 6)))
}

agg_fixture_enroll <- function() {
  data.frame(LEAID = c("3600077", "3600087", "0100005"), YEAR = "23-24",
             RACE = "BL", SEX = "M", stu_enroll = c(100, 300, 50),
             observed_arrests = c(2, 3, 1), stringsAsFactors = FALSE)
}

agg_fixture_dim <- function() {
  data.frame(LEAID = c("3600077", "3600087", "0100005", "3620580"),
             lea_name = c("NYC GD 1", "NYC GD 2", "Alpha SD",
                          "New York City Public Schools"),
             LEA_STATE = c("NY", "NY", "AL", "NY"),
             state_name = c("New York", "New York", "Alabama", "New York"),
             lat = c(40.7, 40.8, 32.1, 40.75), lon = c(-74, -73.9, -86.1, -73.95),
             enrollment = c(1000L, 3000L, 1200L, 4000L),
             parent_leaid = c("3620580", "3620580", NA, NA),
             is_aggregate = c(FALSE, FALSE, FALSE, TRUE), stringsAsFactors = FALSE)
}

agg_summary <- function(draws, enroll = agg_fixture_enroll(), dim = agg_fixture_dim()) {
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbWriteTable(con, "predicted_draws", draws)
  api_path <- tempfile(fileext = ".duckdb")
  build_arrest_summary(con, enroll, dim, api_path, probs = c(0.5, 0.95))
  acon <- DBI::dbConnect(duckdb::duckdb(), dbdir = api_path, read_only = TRUE)
  on.exit(DBI::dbDisconnect(acon, shutdown = TRUE), add = TRUE)
  DBI::dbGetQuery(acon, "SELECT * FROM arrest_summary ORDER BY LEAID, model_id")
}

test_that("the citywide row summarizes the children's per-draw totals", {
  s <- agg_summary(agg_fixture_draws())
  city <- s[s$LEAID == "3620580", ]

  expect_equal(nrow(city), 1L)
  expect_equal(city$count_median, 10)           # not 1 + 1, the summed medians
  expect_equal(city$count_mean, 22 / 3)
  expect_equal(city$count_lower_95, 2)
  expect_equal(city$count_upper_95, 10)
  expect_equal(city$n_draws, 3)
  expect_equal(city$stu_enroll, 400)
  expect_equal(city$observed_arrests, 5)
  expect_equal(city$rate_median, 10 / 400)
  expect_equal(city$LEA_STATE, "NY")
  expect_equal(city$lea_name, "New York City Public Schools")
})

test_that("child and ordinary district rows are unchanged by the aggregate", {
  with_agg <- agg_summary(agg_fixture_draws())
  dim_plain <- agg_fixture_dim()[1:3, ]
  dim_plain$parent_leaid <- NULL
  dim_plain$is_aggregate <- NULL
  without <- agg_summary(agg_fixture_draws(), dim = dim_plain)

  expect_setequal(with_agg$LEAID, c("0100005", "3600077", "3600087", "3620580"))
  expect_equal(with_agg[with_agg$LEAID != "3620580", names(without)], without,
               ignore_attr = TRUE)
})

test_that("each model gets its own citywide row", {
  d <- agg_fixture_draws()
  d2 <- d
  d2$model_id <- d2$subgroup_id <- "unified_m3_mod"
  d2$pred <- d2$pred * 2L
  s <- agg_summary(rbind(d, d2))
  city <- s[s$LEAID == "3620580", ]

  expect_equal(city$model_id, c("unified_m2_mod", "unified_m3_mod"))
  expect_equal(city$count_median, c(10, 20))
})

test_that("a group missing a child district gets no citywide row, and says so", {
  d <- agg_fixture_draws()
  d2 <- d[d$LEAID != "3600087", ]
  d2$model_id <- d2$subgroup_id <- "unified_m3_mod"
  expect_message(s <- agg_summary(rbind(d, d2)), "1 group\\(s\\) skipped")
  city <- s[s$LEAID == "3620580", ]

  expect_equal(city$model_id, "unified_m2_mod")
})

test_that("a child's missing observed count leaves the citywide count missing", {
  e <- agg_fixture_enroll()
  e$observed_arrests[e$LEAID == "3600087"] <- NA
  s <- agg_summary(agg_fixture_draws(), enroll = e)
  city <- s[s$LEAID == "3620580", ]

  expect_true(is.na(city$observed_arrests))
  expect_equal(city$stu_enroll, 400)
  expect_equal(city$count_median, 10)
})

test_that("an aggregate LEAID that is also modeled stops the build", {
  d <- agg_fixture_draws()
  d$LEAID[d$LEAID == "0100005"] <- "3620580"
  expect_error(agg_summary(d), "3620580")
})

test_that("state totals count the city's districts once", {
  path <- tempfile(fileext = ".duckdb")
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
  DBI::dbWriteTable(con, "predicted_draws", agg_fixture_draws())
  DBI::dbDisconnect(con, shutdown = TRUE)
  api_path <- tempfile(fileext = ".duckdb")
  on.exit(unlink(c(path, api_path)))

  build_api_db(path, api_path, agg_fixture_enroll(), agg_fixture_dim(),
               data_release = "test")
  acon <- DBI::dbConnect(duckdb::duckdb(), dbdir = api_path, read_only = TRUE)
  on.exit(DBI::dbDisconnect(acon, shutdown = TRUE), add = TRUE)
  ny <- DBI::dbGetQuery(acon, "SELECT * FROM state_summary WHERE LEA_STATE = 'NY'")

  expect_equal(ny$count_median, 10)
  expect_equal(ny$stu_enroll, 400)
})

test_that("a child with no enrollment row leaves the citywide rate missing", {
  e <- agg_fixture_enroll()
  s <- agg_summary(agg_fixture_draws(), enroll = e[e$LEAID != "3600087", ])
  city <- s[s$LEAID == "3620580", ]

  expect_equal(nrow(city), 1L)
  expect_equal(city$YEAR, "23-24")
  expect_true(is.na(city$stu_enroll))
  expect_true(is.na(city$rate_median))
  expect_equal(city$count_median, 10)
})
