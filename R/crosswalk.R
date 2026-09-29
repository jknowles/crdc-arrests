# Joining CRDC schools to the CCD directory (#8).
#
# CRDC and CCD usually share a 12-character school ID (CRDC's COMBOKEY, CCD's
# NCES ncessch), but not always. The big exception is New York City: CRDC files
# it as one LEA (3620580) while CCD lists its schools under ~32 geographic-
# district LEAIDs, so a direct join drops every NYC school. OCR publishes a
# COMBOKEY -> NCES crosswalk as Appendix K of each wave's Appendix Workbook
# (2021-22 and 2023-24); every CRDC-to-CCD join goes through it.

CROSSWALK_SHEET <- "K. CRDC and EDFacts Crosswalk"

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

#' Read the Appendix K crosswalk from one Appendix Workbook.
#'
#' @param path path to the wave's Appendix Workbook (.xlsx).
#' @param year_full wave, e.g. "2023-24"; selects the "NCES SCH <year>" column.
#' @return data frame: COMBOKEY, ncessch (NA where OCR found no match),
#'   match_step, source_year.
read_crdc_crosswalk <- function(path, year_full) {
  x <- readxl::read_excel(path, sheet = CROSSWALK_SHEET, col_types = "text")
  id_col <- paste("NCES SCH", year_full)
  missing <- setdiff(c("COMBOKEY", id_col, "Matching Step"), names(x))
  if (length(missing)) {
    stop("Appendix K in ", path, " lacks column(s): ", paste(missing, collapse = ", "))
  }
  data.frame(COMBOKEY = x$COMBOKEY, ncessch = x[[id_col]],
             match_step = x[["Matching Step"]], source_year = year_full,
             stringsAsFactors = FALSE)
}

#' Stack per-wave crosswalks, keeping only rows OCR matched to an NCES school.
#'
#' @param crosswalks list of data frames from read_crdc_crosswalk().
#' @return data frame: COMBOKEY, ncessch (12-character), match_step, source_year.
build_crosswalk <- function(crosswalks) {
  xw <- do.call(rbind, crosswalks)
  xw <- xw[!is.na(xw$ncessch) & !is.na(xw$COMBOKEY), ]
  xw$ncessch <- pad12(xw$ncessch)
  xw$COMBOKEY <- pad12(xw$COMBOKEY)
  rownames(xw) <- NULL
  xw
}

#' Read and stack the crosswalks from several Appendix Workbooks.
read_crdc_crosswalks <- function(paths, years_full) {
  stopifnot(length(paths) == length(years_full))
  build_crosswalk(Map(read_crdc_crosswalk, paths, years_full))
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
crdc_ncessch <- function(combokey, crosswalk) {
  dplyr::coalesce(crosswalk$ncessch[match(combokey, crosswalk$COMBOKEY)], combokey)
}

#' How many schools in one wave join CCD, and by which route.
#'
#' @return one-row data frame: year, schools, matched_direct,
#'   recovered_by_crosswalk, unmatched, nyc_schools, nyc_matched. Counts are
#'   distinct schools.
crosswalk_match_summary <- function(crdc, ccd, crosswalk) {
  sch <- dplyr::distinct(crdc, COMBOKEY, LEAID)
  key <- crdc_ncessch(sch$COMBOKEY, crosswalk)
  matched <- key %in% ccd_school_key(ccd)
  nyc <- sch$LEAID == NYC_CRDC_LEAID
  data.frame(
    year = if ("YEAR" %in% names(crdc)) paste(unique(crdc$YEAR), collapse = ",") else NA_character_,
    schools = nrow(sch),
    matched_direct = sum(matched & key == sch$COMBOKEY),
    recovered_by_crosswalk = sum(matched & key != sch$COMBOKEY),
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
    "{s$recovered_by_crosswalk} through the crosswalk, {s$unmatched} dropped unmatched. ",
    "NYC: {s$nyc_matched} of {s$nyc_schools}."))

  ccd <- data.frame(
    NCESSCH = ccd_school_key(ccd),
    ccd_leaid = formatC(as.integer(ccd$leaid), width = 7, flag = "0"),
    ccd_lea_name = as.character(ccd$lea_name),
    highest_grade_offered = ccd$highest_grade_offered,
    lowest_grade_offered = ccd$lowest_grade_offered,
    latitude = ccd$latitude, longitude = ccd$longitude,
    enrollment = ccd$enrollment,
    stringsAsFactors = FALSE)
  crdc$NCESSCH <- crdc_ncessch(crdc$COMBOKEY, crosswalk)
  out <- dplyr::inner_join(crdc, ccd, by = "NCESSCH")
  assign_nyc_districts(out)
}

# NYC schools move from CRDC's single LEA to their CCD geographic district.
assign_nyc_districts <- function(df) {
  df$crdc_leaid <- df$LEAID
  df$crdc_lea_name <- df$LEA_NAME
  nyc <- df$LEAID == NYC_CRDC_LEAID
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
