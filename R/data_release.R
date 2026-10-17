# The release a pipeline run builds. This is the one place it is set: api_db
# stamps it into the API DB's meta table, and the publish scripts tag the Hugging
# Face upload with it. Change it before a run whose published numbers will
# differ from the last release; an existing release tag is never reused or moved.
#
# Reports read a different release. crdc_path() keeps white_paper.qmd and
# supplement.qmd pinned to 2025.1 until they are deliberately re-pointed.
DATA_RELEASE <- "civilytics-crdc-arrests-2026.1"

#' The release tag to publish under: `requested` when given, else DATA_RELEASE.
#'
#' Stops when the API DB was stamped with a different release, because the
#' upload would then put one release's numbers under another release's tag.
#'
#' @param requested a tag passed on the command line, or NA.
#' @param db_release the API DB's meta.data_release, or NA when unreadable.
publish_release <- function(requested = NA_character_, db_release = NA_character_,
                            default = DATA_RELEASE) {
  release <- if (is.na(requested)) default else requested
  if (!is.na(db_release) && !identical(db_release, release)) {
    stop("The API DB is stamped ", db_release, ", but this publish is tagged ",
         release, ". Rebuild api_db for ", release, ", or pass --release=",
         db_release, " to publish the DB as stamped.", call. = FALSE)
  }
  release
}
