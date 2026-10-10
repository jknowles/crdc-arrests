# Data vintages. Each release is one summary DuckDB, fetched from its Hugging
# Face tag into {API_DATA_DIR}/{release}.duckdb, and opened once, read-only, for
# the life of the process. A request picks one with `release=`; unset or
# `latest` means the highest release loaded.

RELEASE_TAG_PREFIX <- "civilytics-crdc-arrests-"

release_tag <- function(id) paste0(RELEASE_TAG_PREFIX, id)

# meta.data_release holds the full tag; the API speaks in bare ids ("2025.1").
release_id_from_meta <- function(x) sub(paste0("^", RELEASE_TAG_PREFIX), "", x)

#' Open one release: its connection, plus what its DB says about itself.
#' @param expect_id the release this DB was fetched as; a DB whose meta names a
#'   different release is refused, so a mislabelled file cannot serve as another.
open_release <- function(db_path, expect_id = NULL) {
  if (!file.exists(db_path))
    stop(sprintf("Release %s: no summary DB at %s.",
                 if (is.null(expect_id)) "?" else expect_id, db_path))
  con <- api_connect(db_path)
  meta <- read_meta(con)
  id <- release_id_from_meta(meta$data_release)
  if (!is.null(expect_id) && !identical(id, expect_id)) {
    api_disconnect(con)
    stop(sprintf("%s holds release %s, not %s.", db_path, id, expect_id))
  }
  models <- read_models(con)
  list(
    id = id, tag = release_tag(id), con = con, meta = meta,
    years = sort(DBI::dbGetQuery(con,
      "SELECT DISTINCT YEAR FROM arrest_summary")$YEAR),
    models = models,
    model_ids = vapply(models, function(m) m$model_id, character(1)),
    default_model = meta$default_model_unified,
    arrest_source = arrest_source(con)
  )
}

AGGREGATE_COLS <- c("parent_leaid", "is_aggregate")

#' The relation estimates are read from. 2026.1 records which districts are
#' aggregates, and of whom, in district_dim; arrest_summary rows take those
#' flags from there unless they already carry them. 2025.1 has neither.
arrest_source <- function(con) {
  if (all(AGGREGATE_COLS %in% DBI::dbListFields(con, "arrest_summary")) ||
      !all(AGGREGATE_COLS %in% DBI::dbListFields(con, "district_dim")))
    return("arrest_summary")
  "(SELECT a.*, d.parent_leaid, d.is_aggregate
      FROM arrest_summary a LEFT JOIN district_dim d USING (LEAID)) arrests"
}

#' The model registry a release was built with: its own `models` table when it
#' has one (2026.1 on), otherwise the static 2025.1 registry.
read_models <- function(con) {
  if (!DBI::dbExistsTable(con, "models")) return(.MODEL_REGISTRY)
  df <- DBI::dbGetQuery(con, "SELECT model_id, family, sample, formula, is_default FROM models")
  lapply(seq_len(nrow(df)), function(i) {
    list(model_id = df$model_id[i], family = df$family[i], sample = df$sample[i],
         formula = df$formula[i], is_default = isTRUE(df$is_default[i]))
  })
}

#' Open every release in `ids`, each from {data_dir}/{id}.duckdb.
load_releases <- function(ids, data_dir) {
  ids <- trimws(ids[nzchar(trimws(ids))])
  if (!length(ids)) stop("No releases configured.")
  releases <- list()
  on.exit(if (length(releases) < length(ids)) close_releases(list(releases = releases)))
  for (id in ids) {
    releases[[id]] <- open_release(file.path(data_dir, paste0(id, ".duckdb")), expect_id = id)
  }
  new_release_set(releases)
}

new_release_set <- function(releases) {
  ids <- names(releases)
  list(releases = releases, latest = ids[which.max(numeric_version(ids))])
}

#' The container's releases: RELEASES (comma-separated) from API_DATA_DIR, or,
#' when RELEASES is unset, the single DB at API_DB_PATH, whatever release it is.
load_releases_from_env <- function() {
  ids <- Sys.getenv("RELEASES")
  if (nzchar(ids)) {
    return(load_releases(strsplit(ids, ",", fixed = TRUE)[[1]],
                         data_dir = Sys.getenv("API_DATA_DIR", "data")))
  }
  rel <- open_release(Sys.getenv("API_DB_PATH", "data/crdc_api.duckdb"))
  new_release_set(stats::setNames(list(rel), rel$id))
}

close_releases <- function(rs) {
  for (rel in rs$releases) api_disconnect(rel$con)
  invisible(NULL)
}

#' Map a `release=` value to an open release. Unset or "latest" is the latest.
resolve_release <- function(rs, x) {
  if (is.null(x) || !nzchar(x) || identical(x, "latest")) return(rs$releases[[rs$latest]])
  if (!x %in% names(rs$releases))
    api_abort(sprintf("release must be one of latest, %s.",
                      paste(names(rs$releases), collapse = ", ")))
  rs$releases[[x]]
}

#' A success envelope stamped with the release that answered it.
release_envelope <- function(rel, data, meta = list()) {
  ok_envelope(data, meta = utils::modifyList(meta, list(data_release = rel$id)))
}

#' GET /releases: each release, newest first, with its years and change notes.
handle_releases <- function(rs, notes_path = "release_notes.json") {
  notes <- if (file.exists(notes_path)) jsonlite::read_json(notes_path) else list()
  ids <- names(rs$releases)
  ids <- ids[order(numeric_version(ids), decreasing = TRUE)]
  data <- lapply(ids, function(id) {
    rel <- rs$releases[[id]]
    list(release = id, tag = rel$tag, is_latest = identical(id, rs$latest),
         years = as.list(rel$years), default_model = rel$default_model,
         notes = notes[[id]])
  })
  release_envelope(rs$releases[[rs$latest]], data,
                   meta = list(total = length(ids), latest = rs$latest))
}
