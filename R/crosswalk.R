# Joining CRDC schools to the CCD directory (#8).
#
# CRDC and CCD usually share a 12-character school ID (CRDC's COMBOKEY, CCD's
# NCES ncessch), but not always. The big exception is New York City: CRDC files
# it as one LEA (3620580) while CCD lists its schools under ~32 geographic-
# district LEAIDs, so a direct join drops every NYC school. OCR publishes a
# COMBOKEY -> NCES crosswalk as Appendix K of each wave's Appendix Workbook
# (2021-22 and 2023-24); every CRDC-to-CCD join goes through it.
#
# The pipeline reads a vendored copy, data/crdc_ncessch_crosswalk.csv, holding
# only the rows that change the join. data-raw/crdc_crosswalk.R rebuilds it
# from the workbooks; data/crdc_ncessch_crosswalk_sources.csv records their
# SHA-256 hashes.
#
# Only NYC schools change LEA. About 200-290 other schools per wave match a CCD
# school in a different LEA and keep their CRDC LEAID, as they always have.

CROSSWALK_CSV <- "data/crdc_ncessch_crosswalk.csv"

#' CRDC's single LEAID for New York City. Its schools are modeled under their
#' CCD geographic districts and aggregated back to this ID for citywide figures.
NYC_CRDC_LEAID <- "3620580"

# Left-pad IDs with zeros to 12 characters, the COMBOKEY / NCES school ID width.
# Base R rather than stringr so the data-layer CI job needs no extra package.
pad12 <- function(x) {
  x <- as.character(x)
  short <- !is.na(x) & nchar(x) < 12
  x[short] <- paste0(strrep("0", 12 - nchar(x[short])), x[short])
  x
}

#' Read the vendored crosswalk.
#'
#' @param path data/crdc_ncessch_crosswalk.csv.
#' @return data frame: COMBOKEY, ncessch, source_year, match_step, comment,
#'   shared_ncessch (TRUE where several CRDC schools map to that NCES ID).
read_vendored_crosswalk <- function(path = CROSSWALK_CSV) {
  x <- utils::read.csv(path, colClasses = "character", na.strings = "")
  need <- c("COMBOKEY", "ncessch", "source_year", "shared_ncessch")
  if (length(setdiff(need, names(x)))) {
    stop(path, " lacks column(s): ", paste(setdiff(need, names(x)), collapse = ", "))
  }
  if (any(nchar(x$COMBOKEY) != 12 | nchar(x$ncessch) != 12, na.rm = TRUE)) {
    stop(path, " has school IDs that are not 12 characters.")
  }
  x$shared_ncessch <- as.logical(x$shared_ncessch)
  x
}

#' Stack per-wave crosswalks, keeping only rows OCR matched to an NCES school.
#'
#' @param crosswalks list of per-wave data frames (data-raw/crdc_crosswalk.R).
#' @return data frame: COMBOKEY, ncessch (12-character), match_step, source_year.
build_crosswalk <- function(crosswalks) {
  xw <- do.call(rbind, crosswalks)
  xw <- xw[!is.na(xw$ncessch) & !is.na(xw$COMBOKEY), ]
  xw$ncessch <- pad12(xw$ncessch)
  xw$COMBOKEY <- pad12(xw$COMBOKEY)
  rownames(xw) <- NULL
  xw
}

#' The COMBOKEY -> NCES mapping to use for one wave.
#'
#' A wave with its own crosswalk uses it. Waves without one (2015-16, 2017-18)
#' use the latest crosswalk; NYC's school IDs are stable across these waves.
#'
#' @param xw stacked crosswalk from build_crosswalk().
#' @param year_full wave, e.g. "2017-18".
#' @return data frame: COMBOKEY, ncessch, one row per COMBOKEY.
crosswalk_for_wave <- function(xw, year_full) {
  xw |>
    dplyr::arrange(COMBOKEY, dplyr::desc(source_year == year_full),
                   dplyr::desc(source_year)) |>
    dplyr::distinct(COMBOKEY, .keep_all = TRUE) |>
    dplyr::select(COMBOKEY, ncessch)
}

# 12-character CCD school key, matching CRDC's COMBOKEY format.
ccd_school_key <- function(ccd) {
  pad12(format(ccd$ncessch_num, scientific = FALSE, trim = TRUE))
}

# The NCES school ID each CRDC school joins CCD on.
#
# A crosswalk mapping is used only where it leads to a CCD school; otherwise
# the school keeps its own COMBOKEY, so a later wave's mapping can never cost an
# earlier wave a school that matched directly. A mapping onto an NCES ID that
# another CRDC school in the same wave holds as its own COMBOKEY is also
# skipped: that is a separate program (Head Start, pre-K) filed against its
# host school, and joining it would give it the host's grade span.
crdc_ncessch <- function(combokey, crosswalk, ccd_keys) {
  mapped <- crosswalk$ncessch[match(combokey, crosswalk$COMBOKEY)]
  use_map <- !is.na(mapped) & mapped %in% ccd_keys & !(mapped %in% combokey)
  ifelse(use_map, mapped, combokey)
}

# Crosswalk mappings skipped because another CRDC school holds the target ID.
crdc_sibling_mappings <- function(combokey, crosswalk) {
  mapped <- crosswalk$ncessch[match(combokey, crosswalk$COMBOKEY)]
  !is.na(mapped) & mapped %in% combokey
}

#' How many schools in one wave join CCD, and by which route.
#'
#' @return one-row data frame: year, schools, matched_direct,
#'   recovered_by_crosswalk, skipped_sibling, unmatched, nyc_schools,
#'   nyc_matched. Counts are distinct schools.
crosswalk_match_summary <- function(crdc, ccd, crosswalk) {
  sch <- dplyr::distinct(crdc, COMBOKEY, LEAID)
  ccd_keys <- ccd_school_key(ccd)
  key <- crdc_ncessch(sch$COMBOKEY, crosswalk, ccd_keys)
  matched <- key %in% ccd_keys
  nyc <- sch$LEAID == NYC_CRDC_LEAID
  data.frame(
    year = if ("YEAR" %in% names(crdc)) paste(unique(crdc$YEAR), collapse = ",") else NA_character_,
    schools = nrow(sch),
    matched_direct = sum(matched & key == sch$COMBOKEY),
    recovered_by_crosswalk = sum(matched & key != sch$COMBOKEY),
    skipped_sibling = sum(crdc_sibling_mappings(sch$COMBOKEY, crosswalk)),
    unmatched = sum(!matched),
    nyc_schools = sum(nyc),
    nyc_matched = sum(nyc & matched),
    stringsAsFactors = FALSE
  )
}

#' Intersect CRDC and CCD data through the Appendix K crosswalk.
#'
#' Keeps CRDC schools that match a CCD school and adds CCD grade span, location
#' and enrollment. NYC schools take their CCD geographic-district LEAID and name;
#' `crdc_leaid` and `crdc_lea_name` keep what CRDC reported for every school.
#'
#' @param crdc CRDC data frame with COMBOKEY, LEAID, LEA_NAME.
#' @param ccd CCD school directory.
#' @param crosswalk data frame with COMBOKEY and ncessch (crosswalk_for_wave()).
#' @return the joined data frame.
intersect_crdc_ccd <- function(crdc, ccd, crosswalk) {
  stopifnot(all(c("COMBOKEY", "ncessch") %in% names(crosswalk)))
  s <- crosswalk_match_summary(crdc, ccd, crosswalk)
  cli::cli_alert_info(paste0(
    "CRDC {s$year} to CCD: {s$schools} schools; {s$matched_direct} matched directly, ",
    "{s$recovered_by_crosswalk} through the crosswalk, {s$unmatched} dropped unmatched ",
    "({s$skipped_sibling} programs filed against another school's ID). ",
    "NYC: {s$nyc_matched} of {s$nyc_schools}."))

  ccd <- data.frame(
    NCESSCH = ccd_school_key(ccd),
    ccd_leaid = ifelse(is.na(ccd$leaid), NA_character_,
                       formatC(as.integer(ccd$leaid), width = 7, flag = "0")),
    ccd_lea_name = as.character(ccd$lea_name),
    highest_grade_offered = ccd$highest_grade_offered,
    lowest_grade_offered = ccd$lowest_grade_offered,
    latitude = ccd$latitude, longitude = ccd$longitude,
    enrollment = ccd$enrollment,
    stringsAsFactors = FALSE)
  crdc$NCESSCH <- crdc_ncessch(crdc$COMBOKEY, crosswalk, ccd$NCESSCH)
  out <- dplyr::inner_join(crdc, ccd, by = "NCESSCH")
  assign_nyc_districts(out)
}

# NYC schools move from CRDC's single LEA to their CCD geographic district.
assign_nyc_districts <- function(df) {
  df$crdc_leaid <- df$LEAID
  df$crdc_lea_name <- df$LEA_NAME
  nyc <- df$LEAID == NYC_CRDC_LEAID
  bad <- nyc & !grepl("^[0-9]{7}$", df$ccd_leaid)
  if (any(bad)) {
    stop(sum(bad), " NYC row(s) matched a CCD school with no valid 7-digit LEAID.")
  }
  df$LEAID[nyc] <- df$ccd_leaid[nyc]
  df$LEA_NAME[nyc] <- df$ccd_lea_name[nyc]
  df$ccd_leaid <- NULL
  df$ccd_lea_name <- NULL
  df
}

#' Districts modeled under a different LEAID than CRDC reported, with their
#' CRDC parent (today, NYC's geographic districts under 3620580).
#'
#' @param model_data combined model data with LEAID, crdc_leaid, crdc_lea_name.
#' @return data frame: LEAID, parent_leaid, parent_name, one row per LEAID.
lea_parents <- function(model_data) {
  model_data |>
    dplyr::filter(crdc_leaid != LEAID) |>
    dplyr::distinct(LEAID, parent_leaid = crdc_leaid, parent_name = crdc_lea_name) |>
    dplyr::distinct(LEAID, .keep_all = TRUE) |>
    as.data.frame()
}

#' Add parent districts to the district dimension.
#'
#' Child districts get `parent_leaid`. Each parent gets one row flagged
#' `is_aggregate`, named as CRDC names it, with the children's summed enrollment.
#' Estimates for that row are built draw-wise from the children, never modeled.
#'
#' @param dim data frame from build_district_dim().
#' @param parents data frame from lea_parents().
#' @return `dim` with parent_leaid and is_aggregate columns.
add_lea_parents <- function(dim, parents) {
  dim$parent_leaid <- parents$parent_leaid[match(dim$LEAID, parents$LEAID)]
  dim$is_aggregate <- FALSE
  for (p in unique(parents$parent_leaid)) {
    kids <- dim[dim$LEAID %in% parents$LEAID[parents$parent_leaid == p], ]
    name <- parents$parent_name[parents$parent_leaid == p][1]
    enroll <- as.integer(sum(kids$enrollment, na.rm = TRUE))
    if (p %in% dim$LEAID) {
      i <- which(dim$LEAID == p)
      dim$lea_name[i] <- name
      dim$enrollment[i] <- enroll
      dim$is_aggregate[i] <- TRUE
    } else {
      dim <- rbind(dim, data.frame(
        LEAID = p, lea_name = name, LEA_STATE = kids$LEA_STATE[1],
        state_name = kids$state_name[1], lat = mean(kids$lat, na.rm = TRUE),
        lon = mean(kids$lon, na.rm = TRUE), enrollment = enroll,
        parent_leaid = NA_character_, is_aggregate = TRUE,
        stringsAsFactors = FALSE))
    }
  }
  rownames(dim) <- NULL
  dim
}
