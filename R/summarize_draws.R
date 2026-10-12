library(DBI)

# Group key columns shared by every summary computation.
.GROUP_KEYS <- c("LEAID", "LEA_STATE", "YEAR", "RACE", "SEX",
                 "model_id", "subgroup_id")

#' SQL that returns the smallest-width HPD interval per group for `value_col`.
#'
#' Generalizes R/db_views_experimental.R to a parameterized, materializable
#' query. k = ceil(prob * n_draws) per group; the HPD is the min-width window
#' of k consecutive ordered draws.
#'
#' @param prob posterior mass in (0,1).
#' @param value_col column to summarize (e.g. "pred").
#' @param source_table table/relation name (default predicted_draws).
#' @param keys character vector of group key column names (default .GROUP_KEYS).
#' @return character SQL returning keys + hpd_lower, hpd_upper.
hpd_bounds_sql <- function(prob, value_col = "pred",
                           source_table = "predicted_draws",
                           keys = .GROUP_KEYS) {
  stopifnot(prob > 0, prob < 1)
  keys_str <- paste(keys, collapse = ", ")
  sprintf("
    WITH counts AS (
      SELECT %s, COUNT(*) AS n_draws,
             CAST(CEIL(%f * COUNT(*)) AS BIGINT) AS k
      FROM %s GROUP BY %s
    ),
    ordered AS (
      SELECT d.*, c.k
      FROM %s d JOIN counts c USING (%s)
    ),
    windows AS (
      SELECT %s, %s AS lower_val,
             LEAD(%s, k-1) OVER (PARTITION BY %s ORDER BY %s) AS upper_val
      FROM ordered
    ),
    widths AS (
      SELECT %s, lower_val, upper_val,
             ROW_NUMBER() OVER (PARTITION BY %s ORDER BY (upper_val-lower_val), lower_val) AS rnb
      FROM windows WHERE upper_val IS NOT NULL
    )
    SELECT %s, lower_val AS hpd_lower, upper_val AS hpd_upper
    FROM widths WHERE rnb = 1",
    keys_str, prob, source_table, keys_str,
    source_table, keys_str,
    keys_str, value_col, value_col, keys_str, value_col,
    keys_str, keys_str,
    keys_str
  )
}

#' Build draw-wise aggregate districts (today, New York City's 3620580).
#'
#' A district_dim row whose `parent_leaid` is set is a child of that aggregate.
#' Within each draw, the children's predicted counts are summed per year, race,
#' sex, model and subgroup, so the aggregate's intervals come from the per-draw
#' totals rather than from summed summaries. A group gets an aggregate only when
#' every child has draws in it; skipped groups are logged.
#'
#' Creates on `draws_con`: `_agg_draws` (aggregate draws), `_agg_enroll`
#' (enrollment and observed arrests, NA if any child's is NA) and the view
#' `_draws_all` (predicted_draws plus `_agg_draws`). Requires `enroll_lookup`
#' to be registered on `draws_con`.
#'
#' @param draws_con open DBI connection holding `predicted_draws`.
#' @param district_dim df from build_district_dim(); no aggregates are built
#'   when it has no `parent_leaid` column.
#' @return the number of aggregate groups built, invisibly.
build_lea_aggregates <- function(draws_con, district_dim) {
  parents <- if ("parent_leaid" %in% names(district_dim)) {
    district_dim[!is.na(district_dim$parent_leaid), c("LEAID", "parent_leaid")]
  } else {
    data.frame(LEAID = character(), parent_leaid = character())
  }
  duckdb::duckdb_register(draws_con, "_lea_parents", parents)
  on.exit(duckdb::duckdb_unregister(draws_con, "_lea_parents"), add = TRUE)

  modeled <- DBI::dbGetQuery(draws_con,
    "SELECT DISTINCT LEAID FROM predicted_draws
      WHERE LEAID IN (SELECT parent_leaid FROM _lea_parents)")$LEAID
  if (length(modeled))
    stop("Aggregate LEAID(s) also modeled, so they would be counted twice: ",
         paste(modeled, collapse = ", "), call. = FALSE)

  keys <- "LEA_STATE, YEAR, RACE, SEX, model_id, subgroup_id"
  pred_type <- DBI::dbGetQuery(draws_con,
    "SELECT data_type FROM information_schema.columns
      WHERE table_name = 'predicted_draws' AND column_name = 'pred'")$data_type

  # Groups in which every child of the aggregate has draws.
  DBI::dbExecute(draws_con, sprintf("
    CREATE OR REPLACE TEMP TABLE _agg_groups AS
    WITH kids AS (
      SELECT DISTINCT p.parent_leaid AS LEAID, d.LEAID AS child, %s
      FROM predicted_draws d JOIN _lea_parents p USING (LEAID)),
    n_kids AS (
      SELECT parent_leaid AS LEAID, COUNT(*) AS n_children
      FROM _lea_parents GROUP BY parent_leaid)
    SELECT LEAID, %s, COUNT(*) AS n_present, MAX(n.n_children) AS n_children
    FROM kids JOIN n_kids n USING (LEAID)
    GROUP BY ALL", keys, keys))
  n <- DBI::dbGetQuery(draws_con, "SELECT
      COUNT(*) FILTER (WHERE n_present = n_children) AS built,
      COUNT(*) FILTER (WHERE n_present < n_children) AS skipped
    FROM _agg_groups")
  if (n$built + n$skipped > 0)
    message(sprintf(
      "build_lea_aggregates: %d aggregate group(s) built, %d group(s) skipped because a child district had no draws.",
      n$built, n$skipped))
  DBI::dbExecute(draws_con, "DELETE FROM _agg_groups WHERE n_present < n_children")

  DBI::dbExecute(draws_con, sprintf("
    CREATE OR REPLACE TEMP TABLE _agg_draws AS
    SELECT p.parent_leaid AS LEAID, %s, d.draw_id,
           CAST(SUM(d.pred) AS %s) AS pred, COUNT(*) AS n_rows
    FROM predicted_draws d
    JOIN _lea_parents p USING (LEAID)
    JOIN _agg_groups g ON g.LEAID = p.parent_leaid AND
      (g.LEA_STATE, g.YEAR, g.RACE, g.SEX, g.model_id, g.subgroup_id) =
      (d.LEA_STATE, d.YEAR, d.RACE, d.SEX, d.model_id, d.subgroup_id)
    GROUP BY ALL", paste0("d.", strsplit(keys, ", ")[[1]], collapse = ", "),
    pred_type))
  short <- DBI::dbGetQuery(draws_con, "
    SELECT COUNT(*) AS n FROM _agg_draws a JOIN _agg_groups g
      USING (LEAID, LEA_STATE, YEAR, RACE, SEX, model_id, subgroup_id)
    WHERE a.n_rows <> g.n_children")$n
  if (short > 0)
    stop(sprintf("build_lea_aggregates: %d aggregate draw(s) do not have one row per child district.",
                 short), call. = FALSE)

  DBI::dbExecute(draws_con, "
    CREATE OR REPLACE TEMP TABLE _agg_enroll AS
    SELECT p.parent_leaid AS LEAID, g.YEAR, g.RACE, g.SEX, g.model_id, g.subgroup_id,
           CASE WHEN COUNT(e.stu_enroll) = COUNT(*) THEN SUM(e.stu_enroll) END
             AS stu_enroll,
           CASE WHEN COUNT(e.observed_arrests) = COUNT(*) THEN SUM(e.observed_arrests) END
             AS observed_arrests
    FROM _lea_parents p
    JOIN _agg_groups g ON g.LEAID = p.parent_leaid
    LEFT JOIN enroll_lookup e
      ON e.LEAID = p.LEAID AND e.YEAR = g.YEAR AND e.RACE = g.RACE AND e.SEX = g.SEX
    GROUP BY ALL")

  DBI::dbExecute(draws_con, sprintf("
    CREATE OR REPLACE TEMP VIEW _draws_all AS
    SELECT LEAID, %s, draw_id, pred FROM predicted_draws
    UNION ALL
    SELECT LEAID, %s, draw_id, pred FROM _agg_draws", keys, keys))
  invisible(n$built)
}

#' Materialize the LEA-level arrest summary into the API DuckDB.
#'
#' Computes count median/mean/sd + HPD intervals per group from a draws
#' connection, derives rate columns by dividing by stu_enroll, joins enrollment
#' and district name/geo, and writes table `arrest_summary` to api_db_path.
#'
#' @param draws_con open DBI connection holding `predicted_draws`.
#' @param enroll_lookup df: LEAID, YEAR, RACE, SEX, stu_enroll, observed_arrests.
#' @param district_dim df from build_district_dim().
#' @param api_db_path path to the (created/overwritten) API DuckDB file.
#' @param probs interval masses to compute (default 0.5, 0.8, 0.95).
build_arrest_summary <- function(draws_con, enroll_lookup, district_dim,
                                 api_db_path, probs = c(0.5, 0.8, 0.95)) {
  # register lookups in the draws connection for joining
  duckdb::duckdb_register(draws_con, "enroll_lookup", enroll_lookup)
  on.exit(duckdb::duckdb_unregister(draws_con, "enroll_lookup"), add = TRUE)

  # Summarize the modeled districts and the draw-wise aggregates together.
  build_lea_aggregates(draws_con, district_dim)

  keys <- paste(.GROUP_KEYS, collapse = ", ")

  # base per-group stats
  base_sql <- sprintf("
    CREATE OR REPLACE TEMP TABLE _base AS
    SELECT %s,
           COUNT(*) AS n_draws,
           quantile_cont(pred, 0.5) AS count_median, -- interpolated median; count_median may be non-integer
           AVG(pred) AS count_mean,
           stddev_samp(pred) AS count_sd
    FROM _draws_all GROUP BY %s", keys, keys)
  DBI::dbExecute(draws_con, base_sql)

  # one HPD temp table per mass
  pct <- function(p) as.integer(round(p * 100))
  for (p in probs) {
    DBI::dbExecute(draws_con, sprintf(
      "CREATE OR REPLACE TEMP TABLE _hpd_%d AS %s",
      pct(p), hpd_bounds_sql(p, "pred", "_draws_all")))
  }

  # assemble: base + hpd masses + enroll + rate derivation
  hpd_joins <- paste(vapply(probs, function(p) sprintf(
    "LEFT JOIN _hpd_%d USING (%s)", pct(p), keys), character(1)), collapse = "\n")
  hpd_cols <- paste(vapply(probs, function(p) sprintf(
    "_hpd_%d.hpd_lower AS count_lower_%d, _hpd_%d.hpd_upper AS count_upper_%d",
    pct(p), pct(p), pct(p), pct(p)), character(1)), collapse = ",\n")
  rate_cols <- paste(c(
    "count_median / NULLIF(stu_enroll,0) AS rate_median",
    "count_mean   / NULLIF(stu_enroll,0) AS rate_mean",
    vapply(probs, function(p) sprintf(
      "count_lower_%d / NULLIF(stu_enroll,0) AS rate_lower_%d,
       count_upper_%d / NULLIF(stu_enroll,0) AS rate_upper_%d",
      pct(p), pct(p), pct(p), pct(p)), character(1))), collapse = ",\n")

  assemble_sql <- sprintf("
    CREATE OR REPLACE TEMP TABLE _summary AS
    WITH joined AS (
      SELECT b.*, %s,
             CASE WHEN a.LEAID IS NULL THEN e.stu_enroll ELSE a.stu_enroll END
               AS stu_enroll,
             CASE WHEN a.LEAID IS NULL THEN e.observed_arrests ELSE a.observed_arrests END
               AS observed_arrests
      FROM _base b
      %s
      LEFT JOIN enroll_lookup e USING (LEAID, YEAR, RACE, SEX)
      LEFT JOIN _agg_enroll a USING (LEAID, YEAR, RACE, SEX, model_id, subgroup_id)
    )
    SELECT *, %s FROM joined", hpd_cols, hpd_joins, rate_cols)
  DBI::dbExecute(draws_con, assemble_sql)

  # Normalize LEAID to 7-char zero-padded form (canonical district_dim format)
  # so that CRDC-derived numeric IDs without leading zeros still join correctly.
  norm_leaid <- function(x) {
    num <- suppressWarnings(!is.na(as.integer(x)))
    out <- as.character(x)
    out[num] <- formatC(as.integer(x[num]), width = 7, flag = "0")
    out
  }

  # pull to R, join district dim (small), write to API DB
  summary_df <- DBI::dbGetQuery(draws_con, "SELECT * FROM _summary")
  summary_df$LEAID <- norm_leaid(summary_df$LEAID)
  district_dim$LEAID <- norm_leaid(district_dim$LEAID)
  summary_df <- merge(summary_df,
                      district_dim[, c("LEAID","lea_name","state_name","lat","lon")],
                      by = "LEAID", all.x = TRUE)

  match_rate <- mean(!is.na(summary_df$lea_name))
  if (match_rate < 0.5)
    warning(sprintf(
      "build_arrest_summary: only %.0f%% of LEAIDs matched district_dim geo; check LEAID formats.",
      100 * match_rate))

  acon <- DBI::dbConnect(duckdb::duckdb(), dbdir = api_db_path, read_only = FALSE)
  on.exit(DBI::dbDisconnect(acon, shutdown = TRUE), add = TRUE, after = FALSE)
  DBI::dbWriteTable(acon, "arrest_summary", summary_df, overwrite = TRUE)
  DBI::dbExecute(acon,
    "CREATE INDEX IF NOT EXISTS idx_as_keys ON arrest_summary (LEAID, YEAR, RACE, SEX, model_id)")
  DBI::dbExecute(acon,
    "CREATE INDEX IF NOT EXISTS idx_as_state ON arrest_summary (LEA_STATE, model_id, YEAR)")
  invisible(api_db_path)
}

.STATE_KEYS <- c("LEA_STATE", "YEAR", "RACE", "SEX", "model_id")

#' Materialize the state-level summary using draw-wise population aggregation.
#'
#' Within each posterior draw, sum predicted counts and enrollment across LEAs in
#' the state, then summarize across draws. Statistically correct (preserves
#' per-draw covariance); distinct from the (1|LEA_STATE) random effect.
build_state_summary <- function(draws_con, enroll_lookup, api_db_path,
                                probs = c(0.5, 0.8, 0.95)) {
  duckdb::duckdb_register(draws_con, "enroll_lookup", enroll_lookup)
  on.exit(duckdb::duckdb_unregister(draws_con, "enroll_lookup"), add = TRUE)
  skeys <- paste(.STATE_KEYS, collapse = ", ")

  # warn when draws contain LEAID-YEAR-RACE-SEX combinations absent from enrollment
  n_missing <- DBI::dbGetQuery(draws_con,
    "SELECT COUNT(*) AS n FROM (
       SELECT DISTINCT LEAID, YEAR, RACE, SEX FROM predicted_draws
       EXCEPT
       SELECT DISTINCT LEAID, YEAR, RACE, SEX FROM enroll_lookup)")$n
  if (n_missing > 0)
    warning(sprintf(
      "build_state_summary: %d LEAID-YEAR-RACE-SEX cells in draws have no enrollment; state rates may be inflated.",
      n_missing))

  # per-draw state totals: join enrollment per LEA-group, sum within draw
  DBI::dbExecute(draws_con, sprintf("
    CREATE OR REPLACE TEMP TABLE _state_draws AS
    SELECT %s, draw_id,
           SUM(d.pred) AS pred,
           SUM(e.stu_enroll) AS draw_enroll
    FROM predicted_draws d
    LEFT JOIN enroll_lookup e USING (LEAID, YEAR, RACE, SEX)
    GROUP BY %s, draw_id", skeys, skeys))

  # enrollment is constant across draws; take MAX as the state denominator
  DBI::dbExecute(draws_con, sprintf("
    CREATE OR REPLACE TEMP TABLE _state_enroll AS
    SELECT %s, MAX(draw_enroll) AS stu_enroll
    FROM _state_draws GROUP BY %s", skeys, skeys))

  # base stats over _state_draws (treat it as the draws table; reuse key set)
  base_sql <- sprintf("
    CREATE OR REPLACE TEMP TABLE _sbase AS
    SELECT %s, COUNT(*) AS n_draws,
           quantile_cont(pred, 0.5) AS count_median, -- interpolated median; count_median may be non-integer
           AVG(pred) AS count_mean, stddev_samp(pred) AS count_sd
    FROM _state_draws GROUP BY %s", skeys, skeys)
  DBI::dbExecute(draws_con, base_sql)

  # HPD per mass over _state_draws using shared helper, partitioning on state keys
  pct <- function(p) as.integer(round(p * 100))
  for (p in probs) {
    DBI::dbExecute(draws_con, sprintf(
      "CREATE OR REPLACE TEMP TABLE _shpd_%d AS %s",
      pct(p), hpd_bounds_sql(p, "pred", "_state_draws", .STATE_KEYS)))
  }

  hpd_joins <- paste(vapply(probs, function(p) sprintf(
    "LEFT JOIN _shpd_%d USING (%s)", pct(p), skeys), character(1)), collapse = "\n")
  hpd_cols <- paste(vapply(probs, function(p) sprintf(
    "_shpd_%d.hpd_lower AS count_lower_%d, _shpd_%d.hpd_upper AS count_upper_%d",
    pct(p), pct(p), pct(p), pct(p)), character(1)), collapse = ",\n")
  rate_cols <- paste(c(
    "count_median / NULLIF(stu_enroll,0) AS rate_median",
    "count_mean   / NULLIF(stu_enroll,0) AS rate_mean",
    vapply(probs, function(p) sprintf(
      "count_lower_%d / NULLIF(stu_enroll,0) AS rate_lower_%d,
       count_upper_%d / NULLIF(stu_enroll,0) AS rate_upper_%d",
      pct(p), pct(p), pct(p), pct(p)), character(1))), collapse = ",\n")

  DBI::dbExecute(draws_con, sprintf("
    CREATE OR REPLACE TEMP TABLE _ssummary AS
    WITH joined AS (
      SELECT b.*, %s, en.stu_enroll
      FROM _sbase b %s
      LEFT JOIN _state_enroll en USING (%s))
    SELECT *, %s FROM joined", hpd_cols, hpd_joins, skeys, rate_cols))

  summary_df <- DBI::dbGetQuery(draws_con, "SELECT * FROM _ssummary")
  acon <- DBI::dbConnect(duckdb::duckdb(), dbdir = api_db_path, read_only = FALSE)
  on.exit(DBI::dbDisconnect(acon, shutdown = TRUE), add = TRUE, after = FALSE)
  DBI::dbWriteTable(acon, "state_summary", summary_df, overwrite = TRUE)
  DBI::dbExecute(acon,
    "CREATE INDEX IF NOT EXISTS idx_ss_keys ON state_summary (LEA_STATE, YEAR, RACE, SEX, model_id)")
  invisible(api_db_path)
}

#' Write the meta table (provenance) into the API DuckDB.
write_api_meta <- function(api_db_path, data_release) {
  acon <- DBI::dbConnect(duckdb::duckdb(), dbdir = api_db_path, read_only = FALSE)
  on.exit(DBI::dbDisconnect(acon, shutdown = TRUE), add = TRUE, after = FALSE)
  meta <- data.frame(
    data_release = data_release,
    citation = "Knowles & Miller 2025",
    default_model_unified = "unified_m2_mod",
    default_model_stratified = "stratified_m2_mod",
    stringsAsFactors = FALSE
  )
  DBI::dbWriteTable(acon, "meta", meta, overwrite = TRUE)
  invisible(api_db_path)
}
