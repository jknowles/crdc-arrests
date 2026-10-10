#' Shared row -> public JSON object mapper for summary tables.
#' LEA-grain rows also say whether they are an aggregate of other districts
#' (the NYC citywide total) and, for a district inside one, its parent.
.summary_row_to_obj <- function(df, ic) {
  lea_grain <- "LEAID" %in% names(df)
  lapply(seq_len(nrow(df)), function(i) {
    r <- df[i, ]
    obj <- list(
      leaid = if (lea_grain) r$LEAID else NULL,
      lea_name = if ("lea_name" %in% names(r)) r$lea_name else NULL,
      state = r$LEA_STATE,
      state_name = if ("state_name" %in% names(r)) r$state_name else NULL,
      lat = if ("lat" %in% names(r)) r$lat else NULL,
      lon = if ("lon" %in% names(r)) r$lon else NULL,
      race = r$RACE, sex = r$SEX, year = r$YEAR, model = r$model_id,
      stu_enroll = r$stu_enroll,
      observed_arrests = if ("observed_arrests" %in% names(r)) r$observed_arrests else NULL,
      rate_median = r$rate_median, rate_lower = r[[ic$rate$lower]], rate_upper = r[[ic$rate$upper]],
      count_median = r$count_median, count_lower = r[[ic$count$lower]], count_upper = r[[ic$count$upper]],
      is_aggregate = if (lea_grain) isTRUE(r$is_aggregate) else NULL,
      parent_leaid = if (lea_grain && !is.null(r$parent_leaid) && !is.na(r$parent_leaid))
        r$parent_leaid else NULL
    )
    obj[!vapply(obj, is.null, logical(1))]
  })
}

#' GET /estimates handler (LEA grain).
handle_estimates <- function(rel, leaid, state, race, sex, year, model,
                             interval, limit, page) {
  model_id <- validate_release_model(rel, model)
  iv <- validate_interval(interval)
  state <- validate_state(state)
  race <- validate_enum(race, ALLOWED_RACE, "race")
  sex  <- validate_enum(sex, ALLOWED_SEX, "sex")
  year <- validate_enum(year, rel$years, "year")
  lim  <- validate_limit(limit); off <- validate_offset(page) * lim

  where <- c("model_id = ?")
  params <- list(model_id)
  add <- function(col, val) if (!is.null(val)) {
    where[[length(where)+1]] <<- sprintf("%s = ?", col); params[[length(params)+1]] <<- val }
  add("LEAID", leaid); add("LEA_STATE", state); add("RACE", race)
  add("SEX", sex); add("YEAR", year)

  ic <- list(rate = interval_cols(iv, "rate"), count = interval_cols(iv, "count"))
  where_sql <- paste(where, collapse = " AND ")

  total <- DBI::dbGetQuery(rel$con, paste(
    "SELECT COUNT(*) n FROM arrest_summary WHERE", where_sql), params = params)$n
  rows <- DBI::dbGetQuery(rel$con, sprintf(
    "SELECT * FROM %s WHERE %s ORDER BY LEAID, RACE, SEX, YEAR LIMIT %d OFFSET %d",
    rel$arrest_source, where_sql, lim, off), params = params)

  release_envelope(rel, .summary_row_to_obj(rows, ic),
    meta = list(total = total, page = validate_offset(page), limit = lim,
                model = model_id, interval = iv))
}
