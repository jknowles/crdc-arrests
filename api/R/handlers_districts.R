#' GET /districts handler: name/geo lookup -> LEAID.
handle_districts <- function(rel, q, state, limit, offset) {
  lim <- validate_limit(limit); off <- validate_offset(offset)
  state <- validate_state(if (!is.null(state) && nzchar(state)) state else NULL)

  where <- c("1=1"); params <- list()
  if (!is.null(q) && nzchar(q)) {
    where[[length(where)+1]] <- "lea_name ILIKE ?"; params[[length(params)+1]] <- paste0("%", q, "%")
  }
  if (!is.null(state)) { where[[length(where)+1]] <- "LEA_STATE = ?"; params[[length(params)+1]] <- state }
  where_sql <- paste(where, collapse = " AND ")

  total <- DBI::dbGetQuery(rel$con, paste("SELECT COUNT(*) n FROM district_dim WHERE", where_sql),
                           params = params)$n
  rows <- DBI::dbGetQuery(rel$con, sprintf(
    "SELECT * FROM district_dim WHERE %s ORDER BY lea_name LIMIT %d OFFSET %d",
    where_sql, lim, off), params = params)

  # 2026.1 marks the NYC citywide row and its geographic districts. 2025.1 has
  # neither column and no aggregates, so every row there is is_aggregate = FALSE.
  has_agg <- all(AGGREGATE_COLS %in% names(rows))
  data <- lapply(seq_len(nrow(rows)), function(i) {
    r <- rows[i, ]
    obj <- list(leaid=r$LEAID, lea_name=r$lea_name, state=r$LEA_STATE,
                state_name=r$state_name, lat=r$lat, lon=r$lon, enrollment=r$enrollment,
                is_aggregate = has_agg && isTRUE(r$is_aggregate))
    if (has_agg && !is.na(r$parent_leaid)) obj$parent_leaid <- r$parent_leaid
    obj
  })
  release_envelope(rel, data, meta = list(total = total, limit = lim, offset = off))
}
