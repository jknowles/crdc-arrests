# Build a tiny API DuckDB (arrest_summary, state_summary, district_dim, meta),
# shaped like release 2025.1: no models table, no parent_leaid / is_aggregate.
fixture_api_db <- function(path = tempfile(fileext = ".duckdb")) {
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
  arrest <- data.frame(
    LEAID="0100005", LEA_STATE="AL", YEAR="21-22", RACE="BL", SEX="M",
    model_id="unified_m2_mod", subgroup_id="unified_m2_mod", n_draws=500L,
    stu_enroll=100L, observed_arrests=3L,
    count_median=5, count_mean=5.1, count_sd=2,
    count_lower_50=4, count_upper_50=6, count_lower_80=3, count_upper_80=8,
    count_lower_95=2, count_upper_95=10,
    rate_median=0.05, rate_mean=0.051,
    rate_lower_50=0.04, rate_upper_50=0.06, rate_lower_80=0.03, rate_upper_80=0.08,
    rate_lower_95=0.02, rate_upper_95=0.10,
    lea_name="Alpha SD", state_name="Alabama", lat=32.1, lon=-86.1,
    stringsAsFactors = FALSE)
  state <- data.frame(
    LEA_STATE="AL", YEAR="21-22", RACE="BL", SEX="M", model_id="unified_m2_mod",
    n_draws=500L, stu_enroll=200L, count_median=6, count_mean=6, count_sd=1,
    count_lower_50=5, count_upper_50=7, count_lower_80=4, count_upper_80=8,
    count_lower_95=3, count_upper_95=9, rate_median=0.03, rate_mean=0.03,
    rate_lower_50=0.025, rate_upper_50=0.035, rate_lower_80=0.02, rate_upper_80=0.04,
    rate_lower_95=0.015, rate_upper_95=0.045, stringsAsFactors=FALSE)
  ddim <- data.frame(LEAID="0100005", lea_name="Alpha SD", LEA_STATE="AL",
    state_name="Alabama", lat=32.1, lon=-86.1, enrollment=1200L,
    stringsAsFactors=FALSE)
  meta <- data.frame(data_release="civilytics-crdc-arrests-2025.1",
    citation="Knowles & Miller 2025", default_model_unified="unified_m2_mod",
    default_model_stratified="stratified_m2_mod", stringsAsFactors=FALSE)
  DBI::dbWriteTable(con, "arrest_summary", arrest)
  DBI::dbWriteTable(con, "state_summary", state)
  DBI::dbWriteTable(con, "district_dim", ddim)
  DBI::dbWriteTable(con, "meta", meta)
  DBI::dbDisconnect(con, shutdown = TRUE)
  path
}

# One arrest_summary row for the 2026.1 fixture.
.fixture_arrest_row <- function(leaid, state, year, lea_name, rate, model = "unified_m2_mod") {
  data.frame(
    LEAID=leaid, LEA_STATE=state, YEAR=year, RACE="BL", SEX="M",
    model_id=model, subgroup_id=model, n_draws=500L,
    stu_enroll=1000L, observed_arrests=NA_integer_,
    count_median=rate * 1000, count_mean=rate * 1000, count_sd=1,
    count_lower_50=1, count_upper_50=2, count_lower_80=1, count_upper_80=3,
    count_lower_95=0, count_upper_95=4,
    rate_median=rate, rate_mean=rate,
    rate_lower_50=rate / 2, rate_upper_50=rate * 2, rate_lower_80=rate / 3,
    rate_upper_80=rate * 3, rate_lower_95=rate / 4, rate_upper_95=rate * 4,
    lea_name=lea_name, state_name=if (state == "NY") "New York" else "Alabama",
    lat=40.7, lon=-74.0, stringsAsFactors = FALSE)
}

# A 2026.1-shaped API DuckDB: a 23-24 wave, the NYC geographic districts with
# their citywide aggregate 3620580, district_dim carrying parent_leaid /
# is_aggregate, and a models table using the "pooled" label.
fixture_api_db_2026 <- function(path = tempfile(fileext = ".duckdb")) {
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = path)
  arrest <- rbind(
    .fixture_arrest_row("0100005", "AL", "21-22", "Alpha SD", 0.05),
    .fixture_arrest_row("0100005", "AL", "23-24", "Alpha SD", 0.04),
    .fixture_arrest_row("3600077", "NY", "23-24", "NYC Geographic District # 2", 0.01),
    .fixture_arrest_row("3600087", "NY", "23-24", "NYC Geographic District #12", 0.03),
    .fixture_arrest_row("3620580", "NY", "23-24", "New York City Public Schools", 0.02)
  )
  state <- data.frame(
    LEA_STATE=c("AL", "NY"), YEAR="23-24", RACE="BL", SEX="M",
    model_id="unified_m2_mod", n_draws=500L, stu_enroll=2000L, count_median=6,
    count_mean=6, count_sd=1, count_lower_50=5, count_upper_50=7, count_lower_80=4,
    count_upper_80=8, count_lower_95=3, count_upper_95=9, rate_median=0.03,
    rate_mean=0.03, rate_lower_50=0.025, rate_upper_50=0.035, rate_lower_80=0.02,
    rate_upper_80=0.04, rate_lower_95=0.015, rate_upper_95=0.045,
    stringsAsFactors=FALSE)
  ddim <- data.frame(
    LEAID=c("0100005", "3600077", "3600087", "3620580"),
    lea_name=c("Alpha SD", "NYC Geographic District # 2", "NYC Geographic District #12",
               "New York City Public Schools"),
    LEA_STATE=c("AL", "NY", "NY", "NY"),
    state_name=c("Alabama", "New York", "New York", "New York"),
    lat=c(32.1, 40.7, 40.8, 40.7), lon=c(-86.1, -74.0, -73.9, -74.0),
    enrollment=c(1200L, 60000L, 30000L, 90000L),
    parent_leaid=c(NA, "3620580", "3620580", NA),
    is_aggregate=c(FALSE, FALSE, FALSE, TRUE),
    stringsAsFactors=FALSE)
  meta <- data.frame(data_release="civilytics-crdc-arrests-2026.1",
    citation="Knowles & Miller 2025", default_model_unified="unified_m2_mod",
    default_model_stratified="stratified_m2_mod", stringsAsFactors=FALSE)
  models <- data.frame(
    model_id=c("unified_m2_mod", "unified_m3_mod"),
    family="unified", sample=c("recent-year", "pooled"),
    formula=c("ARRESTS|trials(stu_enroll) ~ RACE*SEX + referral_rate + (1|LEAID) + (1|LEA_STATE)",
              "ARRESTS|trials(stu_enroll) ~ YEAR + RACE*SEX + (1|LEAID) + (1|LEA_STATE)"),
    is_default=c(TRUE, FALSE), stringsAsFactors=FALSE)
  DBI::dbWriteTable(con, "arrest_summary", arrest)
  DBI::dbWriteTable(con, "state_summary", state)
  DBI::dbWriteTable(con, "district_dim", ddim)
  DBI::dbWriteTable(con, "meta", meta)
  DBI::dbWriteTable(con, "models", models)
  DBI::dbDisconnect(con, shutdown = TRUE)
  path
}

# A data directory holding one {release}.duckdb per release, as the container
# lays it out from RELEASES.
fixture_data_dir <- function(releases = c("2025.1", "2026.1")) {
  dir <- tempfile("api-data-")
  dir.create(dir)
  builders <- list("2025.1" = fixture_api_db, "2026.1" = fixture_api_db_2026)
  for (r in releases) builders[[r]](file.path(dir, paste0(r, ".duckdb")))
  dir
}
