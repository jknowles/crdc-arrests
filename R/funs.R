#' Query prediction draw summaries from database
#'
#' @param con DuckDB connection object
#' @param LEAID Character vector of LEA IDs to filter (optional)
#' @param RACE Character vector of race categories to filter (optional)
#' @param SEX Character vector of sex categories to filter (optional)
#' @param YEAR Character vector of years to filter (optional)
#' @param model Character vector of model IDs to filter (optional)
#' @param confidence_level Confidence level for intervals (default: 0.95 for 95% CI)
#' @param central_tendency Either "mean" or "median" for fitted value (default: "mean")
#' @param table_name Name of the database table (default: "predicted_draws")
#' @return Data frame with summary statistics for each unique combination
get_prediction_summary <- function(con, LEAID = NULL, RACE = NULL, SEX = NULL,
                                  YEAR = NULL, model = NULL,
                                  confidence_level = 0.95,
                                  central_tendency = c("mean", "median"),
                                  table_name = "predicted_draws")
                                  {

  central_tendency <- match.arg(central_tendency)

  # Calculate quantiles for confidence intervals
  alpha <- 1 - confidence_level
  lower_q <- alpha / 2
  upper_q <- 1 - alpha / 2

  # Build WHERE conditions (same logic as first function)
  where_conditions <- c()

  if (!is.null(LEAID)) {
    leaid_list <- paste0("'", LEAID, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("LEAID IN (", leaid_list, ")"))
  }

  if (!is.null(RACE)) {
    race_list <- paste0("'", RACE, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("RACE IN (", race_list, ")"))
  }

  if (!is.null(SEX)) {
    sex_list <- paste0("'", SEX, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("SEX IN (", sex_list, ")"))
  }

  if (!is.null(YEAR)) {
    year_list <- paste0("'", YEAR, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("YEAR IN (", year_list, ")"))
  }

  if (!is.null(model)) {
    model_list <- paste0("'", model, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("model_id IN (", model_list, ")"))
  }

  # Build the summary query
  fitted_value_sql <- ifelse(central_tendency == "mean",
                            "AVG(pred)",
                            "PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY pred)")

  query <- paste0("
    SELECT
      model_id,
      subgroup_id,
      LEAID,
      LEA_STATE,
      YEAR,
      RACE,
      SEX,
      COUNT(draw_id) as n_draws,
      ", fitted_value_sql, " as fitted_value,
      STDDEV(pred) as sd,
      MIN(pred) as min_pred,
      MAX(pred) as max_pred,
      PERCENTILE_CONT(", lower_q, ") WITHIN GROUP (ORDER BY pred) as ci_lower,
      PERCENTILE_CONT(", upper_q, ") WITHIN GROUP (ORDER BY pred) as ci_upper
    FROM ", table_name)

  # Add WHERE clause if we have conditions
  if (length(where_conditions) > 0) {
    query <- paste(query, "WHERE", paste(where_conditions, collapse = " AND "))
  }

  # Add GROUP BY and ORDER BY
  query <- paste(query, "
    GROUP BY model_id, subgroup_id, LEAID, LEA_STATE, YEAR, RACE, SEX
    ORDER BY model_id, LEAID, YEAR, RACE, SEX
  ")

  # Execute query and return results
  # Use message() instead of cat() to allow suppression in Quarto/Knitr
  # Check if we're in a reporting environment (Quarto/Knitr) and suppress output if so
  in_report <- !is.null(getOption("knitr.in.progress")) ||
              !is.null(getOption("quarto.render")) ||
              !is.null(Sys.getenv("QUARTO_PROJECT_DIR", unset = NA))

  result <- dbGetQuery(con, query)

  # Add helpful metadata as attributes
  attr(result, "confidence_level") <- confidence_level
  attr(result, "central_tendency") <- central_tendency

  if (!in_report) {
    message("Executing summary query with ", confidence_level*100, "% confidence intervals using ", central_tendency)
    message("Query:\n", query, "\n\n")
    message("Returned ", nrow(result), " summary rows")
  }
  return(result)
}


#' Query prediction draw summaries aggregated by state
#'
#' @param con DuckDB connection object
#' @param LEA_STATE Character vector of state codes to filter (optional)
#' @param RACE Character vector of race categories to filter (optional)
#' @param SEX Character vector of sex categories to filter (optional)
#' @param YEAR Character vector of years to filter (optional)
#' @param model Character vector of model IDs to filter (optional)
#' @param confidence_level Confidence level for intervals (default: 0.95 for 95% CI)
#' @param central_tendency Either "mean" or "median" for fitted value (default: "mean")
#' @param table_name Name of the database table (default: "predicted_draws")
#' @return Data frame with summary statistics aggregated by state
get_state_prediction_summary <- function(con, LEA_STATE = NULL, RACE = NULL, SEX = NULL,
                                        YEAR = NULL, model = NULL,
                                        confidence_level = 0.95,
                                        central_tendency = c("mean", "median"),
                                        table_name = "predicted_draws")
                                        {

  central_tendency <- match.arg(central_tendency)

  # Calculate quantiles for confidence intervals
  alpha <- 1 - confidence_level
  lower_q <- alpha / 2
  upper_q <- 1 - alpha / 2

  # Build WHERE conditions
  where_conditions <- c()

  if (!is.null(LEA_STATE)) {
    state_list <- paste0("'", LEA_STATE, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("LEA_STATE IN (", state_list, ")"))
  }

  if (!is.null(RACE)) {
    race_list <- paste0("'", RACE, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("RACE IN (", race_list, ")"))
  }

  if (!is.null(SEX)) {
    sex_list <- paste0("'", SEX, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("SEX IN (", sex_list, ")"))
  }

  if (!is.null(YEAR)) {
    year_list <- paste0("'", YEAR, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("YEAR IN (", year_list, ")"))
  }

  if (!is.null(model)) {
    model_list <- paste0("'", model, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("model_id IN (", model_list, ")"))
  }

  # Build the summary query - aggregating across all districts within each state
  fitted_value_sql <- ifelse(central_tendency == "mean",
                            "AVG(pred)",
                            "PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY pred)")

  query <- paste0("
    SELECT
      model_id,
      subgroup_id,
      LEA_STATE,
      YEAR,
      RACE,
      SEX,
      COUNT(DISTINCT LEAID) as n_districts,
      COUNT(draw_id) as n_draws,
      COUNT(draw_id) / COUNT(DISTINCT draw_id) as n_observations,
      ", fitted_value_sql, " as fitted_value,
      STDDEV(pred) as sd,
      MIN(pred) as min_pred,
      MAX(pred) as max_pred,
      PERCENTILE_CONT(", lower_q, ") WITHIN GROUP (ORDER BY pred) as ci_lower,
      PERCENTILE_CONT(", upper_q, ") WITHIN GROUP (ORDER BY pred) as ci_upper
    FROM ", table_name)

  # Add WHERE clause if we have conditions
  if (length(where_conditions) > 0) {
    query <- paste(query, "WHERE", paste(where_conditions, collapse = " AND "))
  }

  # Group by state instead of individual districts
  query <- paste(query, "
    GROUP BY model_id, subgroup_id, LEA_STATE, YEAR, RACE, SEX
    ORDER BY model_id, LEA_STATE, YEAR, RACE, SEX
  ")

  # Execute query and return results

  result <- dbGetQuery(con, query)

  # Add helpful metadata as attributes
  attr(result, "confidence_level") <- confidence_level
  attr(result, "central_tendency") <- central_tendency
  attr(result, "aggregation_level") <- "state"
    # Execute query and return results
  # Use message() instead of cat() to allow suppression in Quarto/Knitr
  # Check if we're in a reporting environment (Quarto/Knitr) and suppress output if so
  in_report <- !is.null(getOption("knitr.in.progress")) ||
              !is.null(getOption("quarto.render")) ||
              !is.null(Sys.getenv("QUARTO_PROJECT_DIR", unset = NA))

  if(!in_report) {
    message("Returned", nrow(result), "state-level summary rows\n")
    message("Executing state-level summary query with", confidence_level*100, "% confidence intervals using", central_tendency, "\n")
  message("Query:\n", query, "\n\n")

  }

  return(result)
}


#' Query prediction draws from database
#'
#' @param con DuckDB connection object
#' @param LEAID Character vector of LEA IDs to filter (optional)
#' @param RACE Character vector of race categories to filter (optional)
#' @param SEX Character vector of sex categories to filter (optional)
#' @param YEAR Character vector of years to filter (optional)
#' @param model Character vector of model IDs to filter (optional)
#' @param table_name Name of the database table (default: "predicted_draws")
#' @return Data frame with all matching prediction draws
get_prediction_draws <- function(con, LEAID = NULL, RACE = NULL, SEX = NULL,
                                YEAR = NULL, model = NULL,
                                table_name = "predicted_draws")
                                {

  # Start building the query
  query <- paste("SELECT * FROM", table_name)
  where_conditions <- c()

  # Build WHERE conditions for each non-null parameter
  if (!is.null(LEAID)) {
    leaid_list <- paste0("'", LEAID, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("LEAID IN (", leaid_list, ")"))
  }

  if (!is.null(RACE)) {
    race_list <- paste0("'", RACE, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("RACE IN (", race_list, ")"))
  }

  if (!is.null(SEX)) {
    sex_list <- paste0("'", SEX, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("SEX IN (", sex_list, ")"))
  }

  if (!is.null(YEAR)) {
    year_list <- paste0("'", YEAR, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("YEAR IN (", year_list, ")"))
  }

  if (!is.null(model)) {
    model_list <- paste0("'", model, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("model_id IN (", model_list, ")"))
  }

  # Add WHERE clause if we have conditions
  if (length(where_conditions) > 0) {
    query <- paste(query, "WHERE", paste(where_conditions, collapse = " AND "))
  }

  # Add ordering for consistent results
  query <- paste(query, "ORDER BY model_id, LEAID, LEA_STATE, YEAR, RACE, SEX, draw_id")
  result <- dbGetQuery(con, query)
   # Use message() instead of cat() to allow suppression in Quarto/Knitr
  # Check if we're in a reporting environment (Quarto/Knitr) and suppress output if so
  in_report <- !is.null(getOption("knitr.in.progress")) ||
              !is.null(getOption("quarto.render")) ||
              !is.null(Sys.getenv("QUARTO_PROJECT_DIR", unset = NA))
  if(!in_report) {
    # Execute query and return results
    message("Executing query:\n", query, "\n\n")
    message("Returned", nrow(result), "rows\n")
  }

  return(result)
}

#' Query prediction draw summaries aggregated by state - sum of fitted values
#'
#' @param con DuckDB connection object
#' @param LEA_STATE Character vector of state codes to filter (optional)
#' @param RACE Character vector of race categories to filter (optional)
#' @param SEX Character vector of sex categories to filter (optional)
#' @param YEAR Character vector of years to filter (optional)
#' @param model Character vector of model IDs to filter (optional)
#' @param table_name Name of the database table (default: "predicted_draws")
#' @return Data frame with sum of fitted values by draw_id and state
get_state_prediction_draws <- function(con, LEA_STATE = NULL, RACE = NULL, SEX = NULL,
                                       YEAR = NULL, model = NULL,
                                       table_name = "predicted_draws")
{
  # Build WHERE conditions
  where_conditions <- c()

  if (!is.null(LEA_STATE)) {
    # Handle "ALL" case - if LEA_STATE is "ALL", we don't filter by state
    if (length(LEA_STATE) == 1 && LEA_STATE == "ALL") {
      # Don't add any state filtering condition - return all states
    } else {
      state_list <- paste0("'", LEA_STATE, "'", collapse = ",")
      where_conditions <- c(where_conditions, paste0("LEA_STATE IN (", state_list, ")"))
    }
  }

  if (!is.null(RACE)) {
    # Handle "ALL" case - if RACE is "ALL", we don't filter by race
    if (length(RACE) == 1 && RACE == "ALL") {
      # Don't add any race filtering condition - return all races
    } else {
      race_list <- paste0("'", RACE, "'", collapse = ",")
      where_conditions <- c(where_conditions, paste0("RACE IN (", race_list, ")"))
    }
  }

  if (!is.null(SEX)) {
    # Handle "ALL" case - if SEX is "ALL", we don't filter by sex
    if (length(SEX) == 1 && SEX == "ALL") {
      # Don't add any sex filtering condition - return all sexes
    } else {
      sex_list <- paste0("'", SEX, "'", collapse = ",")
      where_conditions <- c(where_conditions, paste0("SEX IN (", sex_list, ")"))
    }
  }

  if (!is.null(YEAR)) {
    year_list <- paste0("'", YEAR, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("YEAR IN (", year_list, ")"))
  }

  if (!is.null(model)) {
    model_list <- paste0("'", model, "'", collapse = ",")
    where_conditions <- c(where_conditions, paste0("model_id IN (", model_list, ")"))
  }

  # Build the query - sum fitted values by draw_id and state
  # When RACE or SEX is "ALL", we collapse the data by summing within each state
  # and exclude those columns from the result

  # Check if we need to collapse by RACE or SEX
  collapse_race <- !is.null(RACE) && length(RACE) == 1 && RACE == "ALL"
  collapse_sex <- !is.null(SEX) && length(SEX) == 1 && SEX == "ALL"

  # Build the query based on whether we're collapsing
  if (collapse_race || collapse_sex) {
    # When collapsing, don't include the collapsed columns in SELECT
    query <- paste0("
      SELECT
        model_id,
        draw_id,
        LEA_STATE,
        YEAR,
        SUM(pred) as fitted_value,
        COUNT(DISTINCT LEAID) as n_districts
      FROM ", table_name)
  } else {
    # When not collapsing, include all columns
    query <- paste0("
      SELECT
        model_id,
        draw_id,
        LEA_STATE,
        YEAR,
        RACE,
        SEX,
        SUM(pred) as fitted_value,
        COUNT(DISTINCT LEAID) as n_districts
      FROM ", table_name)
  }

  # Add WHERE clause if we have conditions
  if (length(where_conditions) > 0) {
    query <- paste(query, "WHERE", paste(where_conditions, collapse = " AND "))
  }

  # Build GROUP BY clause based on whether we're collapsing
  if (collapse_race || collapse_sex) {
    # When collapsing, group by all columns except the collapsed ones
    query <- paste(query, "
      GROUP BY model_id, draw_id, LEA_STATE, YEAR
      ORDER BY model_id, LEA_STATE, YEAR")
  } else {
    # When not collapsing, group by all columns
    query <- paste(query, "
      GROUP BY model_id, draw_id, LEA_STATE, YEAR, RACE, SEX
      ORDER BY model_id, LEA_STATE, YEAR, RACE, SEX")
  }

  # Execute query and return results
  result <- dbGetQuery(con, query)

  # Use message() instead of cat() to allow suppression in Quarto/Knitr
  # Check if we're in a reporting environment (Quarto/Knitr) and suppress output if so
  in_report <- !is.null(getOption("knitr.in.progress")) ||
              !is.null(getOption("quarto.render")) ||
              !is.null(Sys.getenv("QUARTO_PROJECT_DIR", unset = NA))

  if(!in_report) {
    message("Returned ", nrow(result), " state-level draw summary rows\n")
    message("Executing state-level draw summary query\n")
    message("Query:\n", query, "\n\n")
  }

  return(result)
}

#' Calculate summary statistics for one or more brms models
#'
#' @param models A single `brmsfit` object or a list of such objects.
#' @param model_prefix Optional prefix that will be prepended to the generated
#'   `model_name`. Useful when the same function is called on several groups of
#'   models (e.g., “baseline”, “sensitivity”).
#'
#' @return A data.frame where each row corresponds to a model and contains
#'   key diagnostics (R‑hat, ESS, runtime, etc.).
#' @examples
#' \dontrun{
#'   stats <- calculate_model_stats(my_brms_fit)
#' }
calculate_model_stats <- function(models, model_prefix = NULL) {
  # -------------------------------------------------------------------------
  # Helper utilities ---------------------------------------------------------
  # -------------------------------------------------------------------------

  ## Convert a single brmsfit object to a list for uniform processing
  as_model_list <- function(x) {
    if (inherits(x, "brmsfit")) list(x) else x
  }

  ## Safely extract an element that may be NULL; returns NA when missing
  safe_extract <- function(obj, path, default = NA) {
    Reduce(function(o, p) {
      if (is.null(o)) return(NULL)
      o[[p]]
    }, path, obj) %||% default
  }

  ## Compute the worst R‑hat across fixed and random effects
  get_worst_rhat <- function(summ) {
    rhat_vals <- c(summ$fixed$Rhat,
                    unlist(lapply(summ$random, `[[`, "Rhat"), use.names = FALSE))
    max(rhat_vals, na.rm = TRUE)
  }

  ## Gather Bulk ESS from fixed and random effects
  get_bulk_ess_stats <- function(summ) {
    ess_vals <- c(summ$fixed$Bulk_ESS,
                  unlist(lapply(summ$random, `[[`, "Bulk_ESS"), use.names = FALSE))
    list(min = min(ess_vals, na.rm = TRUE),
         mean = mean(ess_vals, na.rm = TRUE))
  }

  # -------------------------------------------------------------------------
  # Normalise input ----------------------------------------------------------
  # -------------------------------------------------------------------------

  models_list <- if (!is.list(models) || inherits(models, "brmsfit")) {
    as_model_list(models)
  } else {
    models
  }

  # Early‑exit guard – return an empty data.frame with the correct columns
  if (length(models_list) == 0L) {
    warning("No models supplied to calculate_model_stats()")
    return(data.frame())
  }

  # -------------------------------------------------------------------------
  # Main loop ---------------------------------------------------------------
  # -------------------------------------------------------------------------

  results <- lapply(seq_along(models_list), function(i) {
    model <- models_list[[i]]

    if (!inherits(model, "brmsfit")) {
      warning(sprintf("Item %d is not a brmsfit object – skipping", i))
      return(NULL)
    }

    # Model identifiers -------------------------------------------------------
    model_id   <- safe_extract(model, c("id"), paste0("model_", i))
    model_name <- if (is.null(model_prefix)) model_id else sprintf("%s_%s",
                                                                 model_prefix,
                                                                 model_id)

    # Core diagnostics --------------------------------------------------------
    summ      <- summary(model)
    timings   <- brms:::elapsed_time(model)

    worst_rhat  <- get_worst_rhat(summ)
    bulk_ess    <- get_bulk_ess_stats(summ)

    # Miscellaneous counts ----------------------------------------------------
    parameters   <- sum(unlist(model$fit@par_dims, use.names = FALSE))
    data_rows    <- nrow(model$data)

    # Runtime (minutes) – guard against missing timing info -------------------
    runtime_min  <- if (!is.null(timings$total)) {
      max(timings$total, na.rm = TRUE) / 60
    } else NA_real_

    # Assemble a single‑row data.frame ----------------------------------------
    data.frame(
      model_name     = model_name,
      model_id       = model_id,
      ndraws         = ndraws(model),
      chains         = nchains(model),
      threads        = safe_extract(model, c("threads", "threads")),
      thin           = brms:::nthin(model),
      leas           = safe_extract(summ, c("ngrps", "LEAID")),
      parameters     = parameters,
      worst_rhat     = worst_rhat,
      min_bulk_ess   = bulk_ess$min,
      mean_bulk_ess  = bulk_ess$mean,
      runtime_minutes= runtime_min,
      data_rows      = data_rows,
      stringsAsFactors = FALSE
    )
  })

  # Remove any NULL entries (e.g., skipped objects) and bind rows ----------
  results <- do.call(rbind, Filter(Negate(is.null), results))

  return(results)
}
# -------------------------------------------------------------------------


# Model cov summary function
calculate_model_cov_summaries <- function(model_list, ndraws = 100, type = "sg") {
  # Initialize an empty dataframe to store results
  results_df <- NULL

  # Loop through each model in the list using base R
  for (i in seq_along(model_list)) {
    # Get the current model
    m_tmp <- model_list[[i]]

    # Add predicted draws
    tmp <- add_predicted_draws(m_tmp$data, m_tmp, ndraws = ndraws)

    # Extract RACE and SEX from model id
    tmp$RACE <- substr(m_tmp$id, 1, 2)
    tmp$SEX <- substr(m_tmp$id, 4, 4)

    # Perform the summarization
    model_results <- tmp |>
      group_by(LEA_STATE, LEAID, RACE, SEX) |>
      summarize(
        ARRESTS = first(ARRESTS),
        stu_enroll = first(stu_enroll),
        estimate = median(.prediction / (stu_enroll / 1000)),
        .groups = "drop"
      ) |>
      group_by(RACE, SEX) |>
      summarize(
        enroll = sum(stu_enroll),
        arrests = sum(ARRESTS),
        mean_arr = mean(estimate),
        sd_arr = sd(estimate),
        .groups = "drop"
      ) |>
      mutate(
        cov_arr = (sd_arr / mean_arr) * 100,
        type = type  # Adding model identifier to track source
      )

    # Append to results dataframe
    if (is.null(results_df)) {
      results_df <- model_results
    } else {
      results_df <- rbind(results_df, model_results)
    }
  }

  return(results_df)
}


# intersect_crdc_ccd() lives in R/crosswalk.R: the join runs through OCR's
# Appendix K crosswalk.

#' Generate subset data for modeling
#'
#' @param data The full dataset to subset
#' @param race_val Race value to filter by
#' @param sex_val Sex value to filter by
#'
#' @return A stan_list object ready for brms modeling
generate_subset_data <- function(data, race_val, sex_val) {
  subset_data <- data %>%
    filter(RACE == race_val, SEX == sex_val)

  # Ensure all required variables are present and properly formatted
  subset_data <- subset_data %>%
    filter(!is.na(ARRESTS), !is.na(stu_enroll), !is.na(referral_rate), !is.na(total_referrals)) %>%
    filter(stu_enroll > 0) %>%  # Ensure we have valid denominators
    droplevels()  # Remove unused factor levels

  # Convert YEAR to factor if it isn't already, and ensure it has proper levels
  if (!is.factor(subset_data$YEAR)) {
    subset_data$YEAR <- as.factor(subset_data$YEAR)
  }
t
  # Ensure LEAID is properly formatted for random effects
  if (!is.factor(subset_data$LEAID)) {
    subset_data$LEAID <- as.factor(subset_data$LEAID)
  }

  stan_list <- brms::make_standata(
    ARRESTS | trials(stu_enroll) ~ 1 + YEAR + referral_rate + total_referrals + (1|LEAID),
    family = "binomial",
    data = subset_data,
    threads = brms::threading(2)
  )
  return(stan_list)
}

#' Generate demographic data for modeling
#'
#' @param data The full dataset to process
#'
#' @return A processed data frame ready for modeling
generate_demographic_data <- function(data) {
  # Ensure all required variables are present and properly formatted
  subset_data <- data %>%
    filter(stu_enroll > 0)

  # Convert YEAR to factor if it isn't already, and ensure it has proper levels
  if (!is.factor(subset_data$YEAR)) {
    subset_data$YEAR <- as.factor(subset_data$YEAR)
  }

  # Ensure LEAID is properly formatted for random effects
  if (!is.factor(subset_data$LEAID)) {
    subset_data$LEAID <- as.factor(subset_data$LEAID)
  }

  # Ensure LEAID is properly formatted for random effects
  if (!is.factor(subset_data$LEA_STATE)) {
    subset_data$LEA_STATE <- as.factor(subset_data$LEA_STATE)
  }

  # # Add metadata for tracking which demographic group this is
  subset_data <- subset_data |>
    mutate(group = paste(RACE, SEX, sep = "_")) |>
    as.data.frame()

  return(subset_data)
}

#' One name per LEA, taken from the latest wave that gives the LEA a name.
#'
#' Wave labels sort chronologically as strings from "15-16" through "98-99".
#' A blank or missing name in a later wave does not replace an earlier one.
#'
#' @param data data frame with LEAID, LEA_NAME and YEAR.
#' @return data frame with LEAID and last_name, one row per named LEAID.
canonical_lea_names <- function(data) {
  data |>
    distinct(LEAID, LEA_NAME, YEAR) |>
    filter(!is.na(LEA_NAME), nzchar(trimws(LEA_NAME))) |>
    arrange(LEAID, desc(YEAR)) |>
    distinct(LEAID, .keep_all = TRUE) |>
    select(LEAID, last_name = LEA_NAME)
}

#' Collapse CRDC data to LEA level
#'
#' Counts and rates cover the school cells that reported. `stu_enroll` is the
#' enrollment of the cells that reported arrests (the models' binomial trials),
#' `ref_enroll` that of the cells that reported referrals, and `enroll_all`
#' every student; `share_enroll_reported` is stu_enroll / enroll_all. An LEA
#' subgroup with no reporting cell has ARRESTS = NA and leaves the models
#' through restrict_model_data().
#'
#' @param combined_data The combined CRDC and CCD data
#'
#' @return A collapsed data frame at the LEA level
crdc_lea_collapse <- function(combined_data) {

  combined_data <- combined_data |> filter(highest_grade_offered >= 7)

  lea_names_canonical <- canonical_lea_names(combined_data)

combined_data <- left_join(combined_data |> select(-LEA_NAME),
                          lea_names_canonical |>
                            rename(LEA_NAME = last_name),
                          by = join_by(LEAID))

rm(lea_names_canonical)

# Where there are more arrests than students we reduce
  # arrests to be equal to the number of students enrolled
  combined_data$ARRESTS <- pmin(combined_data$ARRESTS, combined_data$arr_enroll)
  combined_data$REFERRALS <- pmin(combined_data$REFERRALS, combined_data$ref_enroll)

# Collapse to district
dist_ref_arr <- combined_data %>%
  group_by(YEAR, LEA_STATE, LEAID, LEA_NAME, RACE, SEX) %>%
  summarize(ARRESTS = sum_reported(ARRESTS),
            REFERRALS = sum_reported(REFERRALS),
            ref_cells_missing = sum(is.na(REFERRALS)),
            enroll_all = sum(stu_enroll),
            stu_enroll = sum(arr_enroll),
            ref_enroll = sum(ref_enroll)) %>%
  mutate(share_enroll_reported = ifelse(enroll_all > 0, stu_enroll / enroll_all,
                                        NA_real_),
         arrest_rate = scaled_rate(ARRESTS, stu_enroll, scale_factor = 1000),
         referral_rate = scaled_rate(REFERRALS, ref_enroll, scale_factor = 1000)) %>%
  group_by(YEAR, LEA_STATE, LEAID, LEA_NAME) |>
  mutate(total_enroll = sum(stu_enroll[RACE != "TOTAL" &
                                         SEX != "TOTAL"]),
         # A count, not a rate: an LEA missing any referral cell has no total
         # comparable with a whole LEA's, so it gets none (decision for #9).
         total_referrals = lea_total_referrals(REFERRALS, ref_cells_missing,
                                               RACE != "TOTAL" & SEX != "TOTAL")) |>
  select(-ref_cells_missing)

}



#' Calculate scaled rate
#'
#' @param numerator Numerator for the rate calculation
#' @param denominator Denominator for the rate calculation
#' @param scale_factor Factor to scale the result by (default: 1000)
#'
#' @return Scaled rate value
#' Roll staged school rows up to LEA x RACE x SEX for the descriptives templates.
#'
#' Unlike `crdc_lea_collapse()`, it keeps every school, and `stu_enroll` stays
#' every student. Counts sum the reporting schools; rates divide by their
#' enrollment, `arr_enroll` / `ref_enroll`.
descriptives_lea <- function(sch) {
  sch |>
    group_by(YEAR, LEA_STATE, LEAID, RACE, SEX) |>
    summarize(ARRESTS = sum_reported(ARRESTS),
              REFERRALS = sum_reported(REFERRALS),
              stu_enroll = sum(stu_enroll),
              arr_enroll = sum(arr_enroll),
              ref_enroll = sum(ref_enroll),
              jj_count = sum(JJ == "Yes"), .groups = "drop") |>
    le_rates() |>
    group_by(YEAR, LEA_STATE, LEAID) |>
    mutate(total_enroll = sum(stu_enroll[RACE != "TOTAL" & SEX != "TOTAL"]))
}

#' Totals over the caller's grouping of `descriptives_lea()` rows.
#'
#' A group with no reporting LEA has NA counts and rates, not zero.
descriptives_totals <- function(dist) {
  dist |>
    summarize(all_lea_count = dplyr::n_distinct(LEAID),
              lea_any_arr = dplyr::n_distinct(LEAID[which(ARRESTS > 0)]),
              enrollment = sum(stu_enroll),
              arr_enroll = sum(arr_enroll),
              ref_enroll = sum(ref_enroll),
              arrests = sum_reported(ARRESTS),
              referrals = sum_reported(REFERRALS)) |>
    mutate(arrest_rate = scaled_rate(arrests, arr_enroll, scale_factor = 1000),
           referral_rate = scaled_rate(referrals, ref_enroll, scale_factor = 1000),
           arrest_nnh = arr_enroll / arrests)
}

scaled_rate <- function(numerator, denominator, scale_factor = 1000) {
  result <- rep(NA_real_, length(numerator))
  valid <- denominator != 0
  result[valid] <- numerator[valid] / (denominator[valid] /scale_factor)
  zero_denom <- denominator == 0
  result[zero_denom & numerator == 0] <- 0
  result[zero_denom & numerator > 0] <- NA_real_
  result
}

#' Restrict model data for analysis
#'
#' @param data The full dataset to filter and process
#' @param enrollment_cap Minimum enrollment threshold (default: 30)
#' @param dev_mode Whether to run in development mode (default: FALSE)
#' @param year Specific year to filter by (optional)
#'
#' @return A list containing processed data and factor mappings
restrict_model_data <- function(data, enrollment_cap = 30, dev_mode = FALSE, year = NULL) {

  if (is.null(year)) {
    data <- data |> filter(RACE %in% c("WH", "BL", "AM", "HI"))
    data <- data |> filter(!SEX %in% c("TOTAL"))
    data <- data |> filter(total_enroll >= enrollment_cap)
  } else {
    data <- data |> filter(!SEX %in% c("TOTAL"))
    data <- data |> filter(RACE %in% c("WH", "BL", "AM", "HI")) |>
                     filter(YEAR == year) |>
                    filter(total_enroll >= enrollment_cap)
  }

  # Global filters. Rows missing only referrals stay; the models that use them
  # take referral_model_data().
  data <- data |> filter(LEA_STATE != "PR") |>
          filter(!is.na(ARRESTS), !is.na(stu_enroll))

  if (dev_mode) {
      sampled_leaids <- data |>
      select(LEA_STATE, LEAID) |>
      distinct() |>
      group_by(LEA_STATE) |>
      slice_sample(n = 25) |>  # Sample up to 25, or all if fewer than 25
      pull(LEAID)

    # Filter to only include rows with the sampled LEAIDs
    data <- data |> filter(LEAID %in% sampled_leaids)
  }

  # Shuffle data for better performance parallelizing
  data <- data[sample(nrow(data)),]

  # Where there are more arrests than students we reduce
  # arrests to be equal to the number of students enrolled
  data$ARRESTS <- pmin(data$ARRESTS, data$stu_enroll)
  data$REFERRALS <- pmin(data$REFERRALS, data$ref_enroll)
  # log total referrals to improve sampler performance
  data$total_referrals <- log1p(data$total_referrals)
  data$referral_rate <- log1p(data$referral_rate)

  data <- data |> filter(stu_enroll > 0)

  data <- ungroup(data)
  data <- as.data.frame(data)

  state_factor <- data.frame(
    stan_value = factor(unique(data$LEA_STATE)) |> as.integer(),
    human_value = factor(unique(data$LEA_STATE)) |> as.character()
  )
  lea_factor <- data.frame(
    stan_value = factor(unique(data$LEAID)) |> as.integer(),
    human_value = factor(unique(data$LEAID)) |> as.character()
  )

  # let's convert and store vectors
  out <- list(data = data,
              state_keys = state_factor,
            lea_keys = lea_factor)

  return(out)

}

#' The referral covariates in m5's formula.
M5_REFERRAL_COVARIATES <- c("referral_rate", "total_referrals")

# An LEA-year's total referrals over its subgroup cells, or NA if any school
# cell in them is missing referrals.
lea_total_referrals <- function(referrals, cells_missing, subgroup) {
  if (sum(cells_missing[subgroup]) > 0) return(NA_real_)
  sum_reported(referrals[subgroup])
}

#' Model data for the models with referral covariates (m2, m4, m5).
#'
#' restrict_model_data() keeps LEA subgroups that reported arrests but not
#' referrals. The referral models drop them here, explicitly, rather than
#' through brms's silent NA handling.
#'
#' @param data model data frame.
#' @param covariates the referral covariates the model uses: referral_rate for
#'   m2 and m4, plus total_referrals for m5.
#' @return `data` without rows missing any of `covariates`.
#' @seealso M5_REFERRAL_COVARIATES
referral_model_data <- function(data, covariates = "referral_rate") {
  stopifnot(all(covariates %in% names(data)))
  keep <- stats::complete.cases(data[covariates])
  if (!all(keep)) {
    cli::cli_alert_info(
      "Referral models: dropping {sum(!keep)} of {length(keep)} rows missing referrals.")
  }
  data[keep, , drop = FALSE]
}

make_arrest_priors <- function(int_only = FALSE) {

  wi_priors <- prior(normal(-8, 3), class = "Intercept") +
  prior(cauchy(1, 2), class = "sd", group = "LEAID") +
  prior(cauchy(1, 2), class = "sd", group = "LEA_STATE")

  if (int_only) {
  wi_priors
  } else {
    wi_priors +   prior(normal(0, 5), class = "b") # TODO: Is 5 too big?
  }

}

#' Zero out missing values
#'
#' @param x a numeric vector with missing values
#'
#' @return a numeric vector with missing values replaced by 0
#' @export
#'
#' @examples
#' na_zero(1:10)
#' na_zero(c(NA, NA, 2:10))
na_zero <- function(x) {
  x[is.na(x)] <- 0
  return(x)
}


#' Reshape LE rate data to long format
#'
#' Adds school totals across races, sexes and both. A cell whose arrest
#' (referral) count is missing adds nothing to a total's count or to its
#' denominator, `arr_enroll` (`ref_enroll`); `stu_enroll` keeps every student.
#' A total with no reporting cell is NA.
#'
#' @param sch_referrals The school referrals data
#' @param year The wave being processed, e.g. "23-24". Required.
#'
#' @return A long-format data frame with arrest and referral rates
reshape_le_rate_long <- function(sch_referrals, year) {
  # Remove disability categories we won't use
    sch_referrals <- sch_referrals %>%
      ungroup() %>%
      select(COMBOKEY:SEX, ARRESTS:stu_enroll)

    # Enrollment reserve codes (mostly -9) read as zero students. A positive
    # count over no known students has no denominator, so it is not reported.
    no_enroll_arr <- no_enroll_count(sch_referrals$ARRESTS, sch_referrals$stu_enroll)
    no_enroll_ref <- no_enroll_count(sch_referrals$REFERRALS, sch_referrals$stu_enroll)
    if (any(no_enroll_arr | no_enroll_ref)) {
      cli::cli_alert_warning(paste0(
        "CRDC {year}: {sum(no_enroll_arr | no_enroll_ref)} cells report arrests or ",
        "referrals but no enrollment; left NA."))
    }

    sch_referrals_long <- sch_referrals %>%
    mutate(ARRESTS = ifelse(no_enroll_arr, NA_real_, ARRESTS),
          REFERRALS = ifelse(no_enroll_ref, NA_real_, REFERRALS),
          stu_enroll = na_zero(stu_enroll),
          arr_enroll = ifelse(is.na(ARRESTS), 0, stu_enroll),
          ref_enroll = ifelse(is.na(REFERRALS), 0, stu_enroll)) %>%
    le_rates()

  # Aggregate the total for each race across both sexes
  sch_referrals_long_sex <- sch_referrals_long %>%
    mutate(SEX = "TOTAL") %>%
    le_totals()

  # Aggregate the total for each sex across all races
  sch_referrals_long_race <- sch_referrals_long %>%
    mutate(RACE = "TOTAL") %>%
    le_totals()

  # Aggregate the total for each school across all races and sexes
  sch_referrals_long_total <- sch_referrals_long %>%
    mutate(RACE = "TOTAL") %>%
    mutate(SEX = "TOTAL") %>%
    le_totals()

  # Stack all of these combinations together
  sch_referrals_long <- bind_rows(
    sch_referrals_long,
    sch_referrals_long_race,
    sch_referrals_long_sex,
    sch_referrals_long_total
  )

  rm(sch_referrals_long_race, sch_referrals_long_sex,
    sch_referrals_long_total)

  # Add a year variable
  sch_referrals_long$YEAR <- year
  sch_referrals_long <- sch_referrals_long %>% group_by(COMBOKEY) %>%
  mutate(total_arrests = ARRESTS[RACE == "TOTAL" & SEX == "TOTAL"],
         total_referrals = REFERRALS[RACE == "TOTAL" & SEX == "TOTAL"],
         total_enroll = stu_enroll[RACE == "TOTAL" & SEX == "TOTAL"])

    return(sch_referrals_long)

}

# Cells with a positive count and no known enrollment.
no_enroll_count <- function(count, enroll) {
  !is.na(count) & count > 0 & is.na(enroll)
}

#' Sum the reported values; NA when none were reported.
sum_reported <- function(x) {
  if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
}

# Arrest and referral rates per 1,000, each over its own reporting enrollment.
le_rates <- function(data) {
  mutate(data,
         arrest_rate = scaled_rate(ARRESTS, arr_enroll, scale_factor = 1000),
         referral_rate = scaled_rate(REFERRALS, ref_enroll, scale_factor = 1000))
}

# School totals over the grouping left after RACE and/or SEX are set to TOTAL.
le_totals <- function(data) {
  data %>%
    group_by(COMBOKEY, RACE, SEX) %>%
    summarise(stu_enroll = sum(stu_enroll),
              arr_enroll = sum(arr_enroll),
              ref_enroll = sum(ref_enroll),
              ARRESTS = sum_reported(ARRESTS),
              REFERRALS = sum_reported(REFERRALS), .groups = "drop") %>%
    le_rates()
}

#' Check the long school file before it feeds the model data.
#'
#' Stops the pipeline, naming the failed check, when:
#' - `balanced`: a school lacks one row for every RACE x SEX combination;
#' - `missing_not_counted`: a missing count keeps its enrollment in the
#'   denominator, or a denominator exceeds enrollment (decision 0001);
#' - `totals_add_up`: summed over schools, a school's TOTAL x TOTAL row differs
#'   from the sum of its race-by-sex cells, for counts or enrollments;
#' - `school_total_columns`: `total_arrests`, `total_referrals` or `total_enroll`
#'   differ from the school's TOTAL x TOTAL row;
#' - `national_totals`: schools, arrests or referrals differ from the wave's
#'   recorded totals.
#'
#' @param sch_referrals_long `fullref_data`, from `reshape_le_rate_long()`.
#' @param year The wave, e.g. `RECENT_YEAR`. Required.
#' @param expected One row per wave: `year`, `schools`, `arrests`, `referrals`.
#' @return TRUE, invisibly, when every check passes.
validate_le <- function(sch_referrals_long, year,
                        expected = CRDC_NATIONAL_TOTALS) {
  x <- ungroup(sch_referrals_long)
  # `msg` is a cli template over the caller's variables.
  fail <- function(check, msg) {
    detail <- cli::format_inline(msg, .envir = parent.frame())
    cli::cli_abort(c("validate_le() check {.val {check}} failed for CRDC {year}.",
                     x = "{detail}"), call = NULL)
  }
  is_cell <- x$RACE != "TOTAL" & x$SEX != "TOTAL"
  is_tt <- x$RACE == "TOTAL" & x$SEX == "TOTAL"
  cells <- x[is_cell, ]
  tt <- x[is_tt, ]
  n_schools <- dplyr::n_distinct(x$COMBOKEY)

  # balanced
  per_group <- table(x$RACE, x$SEX)
  dupes <- anyDuplicated(x[c("COMBOKEY", "RACE", "SEX")]) > 0
  if (dupes || any(per_group != n_schools)) {
    fail("balanced", paste0(
      "Expected {n_schools} school{?s} in every RACE x SEX group; ",
      "group sizes run {min(per_group)} to {max(per_group)}",
      if (dupes) ", with duplicated rows" else "", "."))
  }

  # missing_not_counted
  bad_arr <- sum(is.na(x$ARRESTS) & x$arr_enroll != 0) +
    sum(x$arr_enroll > x$stu_enroll)
  bad_ref <- sum(is.na(x$REFERRALS) & x$ref_enroll != 0) +
    sum(x$ref_enroll > x$stu_enroll)
  if (bad_arr + bad_ref > 0) {
    fail("missing_not_counted", paste0(
      "{bad_arr} arrest and {bad_ref} referral row{?s} count enrollment ",
      "for a missing count, or more than the rows' enrollment."))
  }

  # totals_add_up
  for (col in c("ARRESTS", "REFERRALS", "stu_enroll", "arr_enroll", "ref_enroll")) {
    cell_sum <- sum(cells[[col]], na.rm = TRUE)
    tt_sum <- sum(tt[[col]], na.rm = TRUE)
    if (!isTRUE(all.equal(cell_sum, tt_sum))) {
      fail("totals_add_up", "{col}: cells sum to {cell_sum}, school totals to {tt_sum}.")
    }
  }

  # school_total_columns
  at <- match(x$COMBOKEY, tt$COMBOKEY)
  for (pair in list(c("total_arrests", "ARRESTS"), c("total_referrals", "REFERRALS"),
                    c("total_enroll", "stu_enroll"))) {
    if (!identical(as.numeric(x[[pair[1]]]), as.numeric(tt[[pair[2]]][at]))) {
      fail("school_total_columns",
           "{pair[1]} differs from the school's TOTAL x TOTAL {pair[2]}.")
    }
  }

  # national_totals
  want <- expected[expected$year == year, ]
  if (nrow(want) != 1) {
    fail("national_totals", "There are no national totals recorded for this wave.")
  }
  got <- c(schools = n_schools,
           arrests = sum(tt$ARRESTS, na.rm = TRUE),
           referrals = sum(tt$REFERRALS, na.rm = TRUE))
  off <- names(got)[got != unlist(want[names(got)])]
  if (length(off)) {
    fail("national_totals", paste0(
      paste(sprintf("%s: %s, recorded %s", off, got[off], unlist(want[off])),
            collapse = "; "), "."))
  }
  invisible(TRUE)
}

incomplete_referrals <- function(sch_ref, year){
    sch_ref <- sch_ref %>% select(COMBOKEY:last_col())
    names(sch_ref) <- gsub("_IDEA_", "_", names(sch_ref))

  incomplete_referrals <- sch_ref %>% select(!matches("TOT_")) %>%
  select(!matches("_504_")) %>%
  # select(!matches("_IDEA_")) %>%
  select(!matches("_LEP_")) %>%
  pivot_longer(cols = matches("SCH_DIS"), names_prefix = "SCH_",
               names_to = c("DISAB", "REF_TYPE", "RACE", "SEX"),
               names_sep = "_")


  incomplete_referrals$RESERVE_CODE <- crdc_missing_code_for(year)(incomplete_referrals$value)

    incomplete_referrals <- incomplete_referrals |>
      filter(!RESERVE_CODE  %in% c("Not Missing", "Not Applicable / Skipped"))
    return(incomplete_referrals)
}

reshape_le <- function(sch_ref, year = "21-22") {
  if (year == "15-16") {
    sch_ref$LEAID <-   stringr::str_pad(sch_ref$LEAID,
      width = 7, side = "left", pad = "0")
    sch_ref$COMBOKEY <- fix_1516_crdc_combokey(sch_ref$LEAID,
                                            sch_ref$SCHID)
    sch_ref <- sch_ref %>% select(LEA_STATE:COMBOKEY,
         matches("SCH_DISCWODIS_REF"),
         matches("SCH_DISCWDIS_REF"),
         matches("SCH_DISCWODIS_ARR"),
         matches("SCH_DISCWDIS_ARR"))

  }

 # TODO: Calculate district level impact of 504 exclusion by total
  # Drop non COMBOKEY identifier columns
  sch_ref <- sch_ref %>% select(COMBOKEY:last_col())
  names(sch_ref) <- gsub("_IDEA_", "_", names(sch_ref))
  instances <- le_instances(sch_ref)
  # One row per school cell; reserve codes become 0 (-9) or NA (missing)
  cells <- sch_ref %>% select(COMBOKEY, matches("SCH_DIS")) %>%
    select(!matches("TOT_")) %>%
    select(!matches("_504_")) %>%
    select(!matches("_LEP_")) %>%
    select(!matches("_EL_")) %>%
    pivot_longer(cols = matches("SCH_DIS"), names_prefix = "SCH_",
                names_to = c("DISAB", "REF_TYPE", "RACE", "SEX"),
                names_sep = "_") %>%
    left_join(instances, by = c("COMBOKEY", "DISAB", "REF_TYPE"))
  cells$referrals <- crdc_le_value(cells$value, cells$instances)
  log_le_reserve_codes(cells, year)
  cells %>%
    group_by(COMBOKEY, DISAB, REF_TYPE, RACE, SEX) %>%
    summarize(referrals = sum(referrals), .groups = "drop") -> sch_referrals
  # status are wide
  sch_referrals %>% pivot_wider(names_from = c(DISAB, REF_TYPE),
                                values_from = referrals,
                                names_sep = "_") -> sch_referrals

  # Sum arrests/referrals across disability categories
  sch_referrals$ARRESTS <- sch_referrals$DISCWDIS_ARR + sch_referrals$DISCWODIS_ARR
  sch_referrals$REFERRALS <- sch_referrals$DISCWDIS_REF + sch_referrals$DISCWODIS_REF

  # Create a school-level total for all arrests and all referrals
  sch_referrals %>%
    group_by(COMBOKEY) %>%
    mutate(total_arrests = sum(ARRESTS),
          total_referrals = sum(REFERRALS)) -> sch_referrals

  return(sch_referrals)

}

#' A school's arrest and referral instance counts (ARRS-1, ARRS-4), long.
#'
#' Keyed to the cell names reshape_le() pivots: DISAB "DISCWODIS" takes the
#' _WODIS count and "DISCWDIS" the _IDEA count, since the modeled cells with
#' disabilities are IDEA cells. Waves that publish no instance counts give zero
#' rows, so every cell's instance count joins as NA.
#'
#' @param sch_ref the Referrals and Arrests file, from COMBOKEY on.
#' @return data frame: COMBOKEY, DISAB, REF_TYPE, instances.
le_instances <- function(sch_ref) {
  map <- expand.grid(REF_TYPE = c("ARR", "REF"), DISAB = c("DISCWODIS", "DISCWDIS"),
                     stringsAsFactors = FALSE)
  map$col <- sprintf("SCH_%sINSTANCES_%s", map$REF_TYPE,
                     ifelse(map$DISAB == "DISCWODIS", "WODIS", "IDEA"))
  map <- map[map$col %in% names(sch_ref), ]
  empty <- data.frame(COMBOKEY = character(), DISAB = character(),
                      REF_TYPE = character(), instances = numeric())
  if (nrow(map) == 0) return(empty)
  rows <- lapply(seq_len(nrow(map)), function(i) {
    data.frame(COMBOKEY = sch_ref$COMBOKEY, DISAB = map$DISAB[i],
               REF_TYPE = map$REF_TYPE[i],
               instances = as.numeric(sch_ref[[map$col[i]]]),
               stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

# Log what the reserve codes in the arrest and referral cells became. Nonbinary
# (X) cells are left out: they are dropped from the model data in every wave.
log_le_reserve_codes <- function(cells, year) {
  cells <- cells[cells$SEX != "X", ]
  coded <- !is.na(cells$value) & cells$value < 0 & cells$value != -9
  missing <- coded & is.na(cells$referrals)
  resolved <- coded & !is.na(cells$referrals)
  by_code <- table(cells$value[missing])
  cli::cli_alert_info(paste0(
    "CRDC {year} arrest/referral cells: {sum(missing)} missing-coded, left NA ",
    "({paste(names(by_code), by_code, sep = ': ', collapse = ', ')}); ",
    "{sum(resolved)} -3 cells read as 0 from a zero instance count, in ",
    "{length(unique(cells$COMBOKEY[resolved]))} schools."))
}

validate_enrollments <- function(data, year) {
  # TODO: Increase the resolution of this validation
  sch_pops <- data
  good_val <- sum(sch_pops$stu_enroll, na.rm = TRUE)
  sch_pops <- na.omit(sch_pops)
    #summary(sch_pops$stu_enroll)
    sch_pops %>% group_by(COMBOKEY) %>%
      mutate(total_enroll = sum(stu_enroll, na.rm = TRUE)) -> sch_pops

  if (year != "17-18"){
    stopifnot(good_val == sum(sch_pops$stu_enroll))
  } else {
    stopifnot(sum(sch_pops$total_enroll) / 14 == sum(sch_pops$stu_enroll, na.rm = TRUE))
  }
}

incomplete_enrollments <- function(data, year) {
  enrollment <- data
    if (year == "15-16") {
    enrollment$COMBOKEY <- fix_1516_crdc_combokey(enrollment$LEAID,
                                            enrollment$SCHID)
      enrollment <- enrollment %>%
        select(LEA_STATE:COMBOKEY, matches("SCH_ENR"))
  }
    enrollment <- enrollment %>% select(COMBOKEY:last_col())

    # Now we exclude counts that will lead to duplication for features we will not use.
    # We want to only retain student counts by SEX and RACE and then pivot the data long
    # so each school has a row for each combination of SEX and RACE
    enrollment %>% select(!matches("TOT_")) %>%
      select(!matches("JJ")) %>%
      select(!matches("_504")) %>%  # drop in all years to avoid double counting
      select(!matches("PSENR")) %>%
      select(!matches("_PS504ENR")) |> #drop in 2021-22
      select(!matches("LEPENR")) %>% select(!matches("LEPPROGENR")) %>%
      select(!matches("_ELENR_")) |> #drop in 2021-22
      select(!matches("_ENR_EL_")) |>
      select(!matches("_PSELPROGENR")) |> #drop in 2021-22
      select(!matches("_ELPROGENR")) |> #drop in 2021-22
      select(!matches("PSELENR_")) |> #drop in 2021-22
      select(!matches("IDEAENR")) %>%
      select(!matches("ENR_IDEA")) %>%
      select(!matches("_LEP_")) %>%
      tidyr::pivot_longer(cols = matches("SCH_ENR_"), names_prefix = "SCH_ENR_",
                  names_to = c("RACE", "SEX"),
                  names_sep = "_") %>% as.data.frame -> sch_pops

  # Nonbinary counts are dropped from the model data in every wave, so they are
  # not reported as incomplete either. Waves before 2021-22 have no X cells.
  sch_pops <- sch_pops |> filter(SEX != "X")
  codes <- crdc_missing_code_for(year)(sch_pops$value)
  incomplete_enrollment <- sch_pops[codes != "Not Missing", ]
  incomplete_enrollment$RESERVE_CODE <- codes[codes != "Not Missing"]
  return(incomplete_enrollment)

}

# Recode race
crdc_race_recode <- function(x) {
  x[x == "WH"] <- "White"
  x[x == "BL"] <- "Black"
  x[x == "TOTAL"] <- "Total"
  x[x == "HI"] <- "Hispanic"
  x[x == "AM"] <- "Amer. Ind."
  return(x)
}

fix_1516_crdc_combokey <- function(LEAID, SCHID) {
  # Pad to the left
  LEAID <- stringr::str_pad(LEAID, width = 7, side = "left", pad = "0")
  #table(nchar(sch_crdc$SCHID))
  # Pad schid to the left
  SCHID <- stringr::str_pad(SCHID, width = 5, side = "left", pad = "0")
  COMBOKEY2 <- paste0(LEAID, SCHID)
  stopifnot(all(nchar(COMBOKEY2) == 12))
  return(COMBOKEY2)
}

sch_denom_enroll <- function(enrollment, year = "21-22") {
  if (year == "15-16") {
     enrollment$COMBOKEY <- fix_1516_crdc_combokey(enrollment$LEAID,
                                            enrollment$SCHID)
    enrollment$LEAID <-   stringr::str_pad(enrollment$LEAID, width = 7, side = "left", pad = "0")
      enrollment <- enrollment %>%
        select(LEA_STATE:COMBOKEY, matches("SCH_ENR"))

  }
  enrollment <- enrollment %>% select(COMBOKEY:last_col())

  # Now we exclude counts that will lead to duplication for features we will not use.
  # We want to only retain student counts by SEX and RACE and then pivot the data long
  # so each school has a row for each combination of SEX and RACE
  enrollment %>% select(!matches("TOT_")) %>%
    select(!matches("JJ")) %>%
    select(!matches("_504")) %>%  # drop in all years to avoid double counting
    select(!matches("PSENR")) %>%
    select(!matches("_PS504ENR")) |> #drop in 2021-22
    select(!matches("LEPENR")) %>% select(!matches("LEPPROGENR")) %>%
    select(!matches("_ELENR_")) |> #drop in 2021-22
    select(!matches("_ENR_EL_")) |>
    select(!matches("_PSELPROGENR")) |> #drop in 2021-22
    select(!matches("_ELPROGENR")) |> #drop in 2021-22
    select(!matches("PSELENR_")) |> #drop in 2021-22
    select(!matches("IDEAENR")) %>%
    select(!matches("ENR_IDEA")) %>%
    select(!matches("_LEP_")) %>%
    tidyr::pivot_longer(cols = matches("SCH_ENR_"), names_prefix = "SCH_ENR_",
                names_to = c("RACE", "SEX"),
                names_sep = "_") %>% as.data.frame -> sch_pops


  # Replace missing data/reserve codes with an NA
  if (year == "15-16") {
    sch_pops$stu_enroll <- crdc_sub_1516(sch_pops$value)
  } else {
    sch_pops$stu_enroll <- crdc_sub(sch_pops$value)
  }

  sch_pops$value <- NULL

  xval <- sum(sch_pops$stu_enroll[sch_pops$SEX == "X"], na.rm = TRUE)
  cli::cli_alert("Removing {xval} students with non-binary sex.")

  sch_pops <- sch_pops |>
    filter(SEX != "X")

  return(sch_pops)

}

get_crdc_sch_data <- function(enrollment, year = NULL) {
  sch_join_data <- enrollment %>% select(LEA_STATE, LEAID, LEA_NAME,
                                       SCHID, SCH_NAME, COMBOKEY, JJ) %>%
  distinct(.keep_all = TRUE)
   if (year == "15-16") {
     sch_join_data$LEAID <-   stringr::str_pad(sch_join_data$LEAID, width = 7,
      side = "left", pad = "0")
    sch_join_data$COMBOKEY <- fix_1516_crdc_combokey(enrollment$LEAID,
                                            enrollment$SCHID)
   }
  return(sch_join_data)
}

#' CRDC identifier columns, read as character so their leading zeros survive.
CRDC_ID_COLS <- c("LEAID", "SCHID", "COMBOKEY")

#' Read one CRDC school-level CSV.
#'
#' Keeps the ID columns as zero-padded character, and maps the 2023-24
#' justice-facility flag `SCH_JUST` to the `JJ` name earlier waves use.
#'
#' @param path path to the CSV.
#' @return data frame.
read_crdc_csv <- function(path) {
  header <- names(utils::read.csv(path, nrows = 1, check.names = FALSE))
  ids <- intersect(CRDC_ID_COLS, header)
  df <- utils::read.csv(path,
    colClasses = stats::setNames(rep("character", length(ids)), ids))
  normalize_crdc_names(df)
}

#' Map CRDC column names that changed between waves onto one vocabulary.
normalize_crdc_names <- function(df) {
  if ("SCH_JUST" %in% names(df) && !"JJ" %in% names(df)) {
    names(df)[names(df) == "SCH_JUST"] <- "JJ"
  }
  df
}

#' Handle CRDC skip and reserve codes
#'
#' @param x A vector of values to process for skip/reserve codes
#'
#' @return A vector with skip/reserve codes converted to NA
crdc_sub <- function(x) {
  # These are truly missing
  x[x == -4] <- NA
  x[x == -5] <- NA
  x[x == -6] <- NA
  # For arrests and referrals these skip patterns occur
  # -9 is most common, NotApplicable/Skipped
  x[x == -9] <- NA
  # -3 is least common and represents a specific failure in skip logic for the arrest/referral (ARRS) module
  x[x == -3] <- NA
  # 11 and 12 represent suppression
  x[x == -11] <- NA # suppressed in 2017-18
  x[x == -12] <- NA # suppressed in 2021-22
  x[x == -13] <- NA
  # -10 is 2023-24 suppression under EO 14168; it appears only in nonbinary (X)
  # cells, which are dropped from the model data.
  x[x == -10] <- NA
  return(x)
}

#' Read one arrest or referral cell, keeping missing reports missing.
#'
#' Only -9 (not applicable / skipped) is a structural zero. Every other reserve
#' code, in any wave, is missing: action plans (-5), force certification (-6),
#' processing failures (-3), suppression (-10 to -12) and the rest.
#'
#' The exception is -3 in a school that reports zero instances (0 or -9) for the
#' cell's disability group. OCR's validation rules (2023-24 Appendix Workbook,
#' sheet G) require instances to be at least the students counted: ARRS_RC4-RC6
#' for arrests, RC1-RC3 for referrals. Zero instances therefore means zero
#' students, and the skip-logic failure (User's Manual 5.4.1.1) hid a zero. In
#' 2023-24 no school without a -3 reports arrested students against zero arrest
#' instances. Only 2023-24 publishes instance counts.
#'
#' @param x cell values.
#' @param instances the school's instance count for the cell's disability group
#'   and type, recycled to `x`; NA where the wave publishes none.
#' @return numeric vector: counts, 0 for structural zeros, NA for missing.
crdc_le_value <- function(x, instances = NA) {
  instances <- rep_len(instances, length(x))
  zero_instances <- !is.na(instances) & instances %in% c(0, -9)
  out <- as.numeric(x)
  out[x == -9] <- 0
  out[x == -3 & zero_instances] <- 0
  out[x < 0 & x != -9 & !(x == -3 & zero_instances)] <- NA
  out
}

# 2015-16 skip and reserve codes
crdc_sub_1516 <- function(x) {
  # These are truly missing
  x[x == -8] <- NA
  x[x == -9] <- NA
  # System error
  x[x == -7] <- NA
  # Action plan and force certified
  x[x == -6] <- NA
  x[x == -5] <- NA
  # Suppressed values
  x[x == -2] <- NA
  return(x)
}

fix_1516_crdc_combokey <- function(LEAID, SCHID) {
  # Pad to the left
  LEAID <- stringr::str_pad(LEAID, width = 7, side = "left", pad = "0")
  #table(nchar(sch_crdc$SCHID))
  # Pad schid to the left
  SCHID <- stringr::str_pad(SCHID, width = 5, side = "left", pad = "0")
  COMBOKEY2 <- paste0(LEAID, SCHID)
  stopifnot(all(nchar(COMBOKEY2) == 12))
  return(COMBOKEY2)
}


na_sum <- function(x) {
  x[is.na(x)] <- 0
  return(sum(x))
}


match_test <- function(x, y, distinct = TRUE) {
  if (distinct) {
    x <- unique(x)
    y <- unique(y)
    cat("**** Distinct Matches ****")
    cat("\n")

  }

  xiny <- sum(x %in% y)
  total_x <- length(x)

  yinx <- sum(y %in% x)
  total_y <- length(y)

  cat("**** Match Summary ****")
  cat("\n")
  cat("X in Y")
  cat("\n")
  cat(paste0("Of the ", total_x, " X values, ", xiny, " (",
             100*round(xiny/total_x, 2), "%) were matched."))
  cat("\n")
  cat("********************************************")
  cat("\n")
  cat("Y in X")
  cat("\n")
  cat(paste0("Of the ", total_y, " Y values, ", yinx, " (",
             100*round(yinx/total_y, 2), "%) were matched."))
  cat("\n")
  cat("******************************************")

}

crdc_missing_code <- function(x) {
  y <- rep("Not Missing", length(x))
  y[x == -3] <- "Skip Logic Failure"
  y[x == -4] <- "Missing Optional Data"
  # What is an action plan?
  y[x == -5] <- "Action Plan"
  # Action plans provide steps on how LEA will collect this in the next
  # administration. Force certified submission do not have action plans.
  # LEAs that are force certified are found in Public-Use Data File User's Manual
  y[x == -6] <- "Force Certified"
  y[x == -8] <- "EdFacts Missing Data"
  y[x == -9] <- "Not Applicable / Skipped"
  y[x == -13] <- "Missing DIND skip logic"

  y[x == -11] <- "Suppressed Data"
  return(y)


}

crdc_missing_code_2122 <- function(x) {
  y <- rep("Not Missing", length(x))
  y[x == -3] <- "Skip Logic Failure"
  y[x == -4] <- "Missing Optional Data"
  # What is an action plan?
  y[x == -5] <- "Action Plan"
  # Action plans provide steps on how LEA will collect this in the next
  # administration. Force certified submission do not have action plans.
  # LEAs that are force certified are found in Public-Use Data File User's Manual
  y[x == -6] <- "Force Certified"
  y[x == -8] <- "EdFacts Missing Data"
  y[x == -9] <- "Not Applicable / Skipped"
  y[x == -13] <- "Missing DIND skip logic"
  y[x == -12] <- "Suppressed Data"
  return(y)


}

#' CRDC 2023-24 reserve codes, from Table 1 of the 2023-24 User's Manual.
crdc_missing_code_2324 <- function(x) {
  y <- rep("Not Missing", length(x))
  y[x == -3] <- "Processing Error"
  y[x == -5] <- "Action Plan"
  y[x == -6] <- "Force Certified"
  y[x == -7] <- "Data are Indeterminable"
  y[x == -9] <- "Not Applicable / Skipped"
  y[x == -10] <- "Suppressed (EO 14168)"
  y[x == -11] <- "Suppressed for Data Quality"
  y[x == -13] <- "Missing DIND skip logic"
  return(y)
}

#' The reserve-code dictionary for one CRDC wave.
#'
#' @param year wave, e.g. "23-24".
#' @return a function mapping values to reserve-code labels.
crdc_missing_code_for <- function(year) {
  switch(year,
    "23-24" = crdc_missing_code_2324,
    "21-22" = crdc_missing_code_2122,
    "17-18" = crdc_missing_code,
    "15-16" = crdc_missing_code_1516,
    stop("No CRDC reserve-code dictionary for year '", year, "'.")
  )
}


#' Identify CRDC missing codes for 2015-16 data
#'
#' @param x A vector of values to identify missing codes for
#'
#' @return A vector with missing code descriptions
crdc_missing_code_1516 <- function(x) {
  y <- rep("Not Missing", length(x))
  y[x == -2] <- "Small Cell Suppression"
  # What is an action plan?
  y[x == -5] <- "Action Plan"
  # Action plans provide steps on how LEA will collect this in the next
  # administration. Force certified submission do not have action plans.
  # LEAs that are force certified are found in Public-Use Data File User's Manual
  y[x == -6] <- "Force Certified"
  y[x == -7] <- "System Error"
  y[x == -8] <- "EdFacts Missing Data"
  y[x == -9] <- "Not Applicable / Skipped"
  return(y)
}

#' Find offending character in string
#'
#' @param x The string to analyze
#' @param maxStringLength Maximum string length to check (default: 256)
#'
#' @return Prints the character by character analysis to console
find_offending_character <- function(x, maxStringLength=256){
  print(x)
  for (c in 1:maxStringLength){
    offendingChar <- substr(x,c,c)
    print(offendingChar) #uncomment if you want the indiv characters printed
    #the next character is the offending multibyte Character
  }
}

#' Parse model name into components
#'
#' @param x The model name string to parse
#' @param prefix Prefix to remove (optional)
#' @param suffix Suffix to remove (optional)
#' @param split Split pattern (default: "_")
#'
#' @return A parsed vector of components from the model name
parse_model_name <- function(x, prefix, suffix, split = "_") {
  if(length(prefix) > 1) {
    prefix <- paste0(prefix, collapse = "|")
  }
  if(length(suffix) > 1) {
    suffix <- paste0(suffix, collapse = "|")
  }
  x <- gsub(prefix, "", x)
  x <- gsub(suffix, "", x)
  x <- stringr::str_split(x, pattern = split, simplify = TRUE)
  return(x)


}

pretty_count <- function(x) {
  x <- round(x, digits = 0)
  x <- prettyNum(x, big.mark = ",")
  return(x)
}


pretty_per <- function (x, ndigit = 1)
{
    if (any(x >= 100) & !all(is.na(x))) {
        message("Values over 100 found, did you mean to use proportions?")
    }
    x <- format(round(x, digits = ndigit + 2) * 100, nsmall = ndigit)
    x <- paste0(x, "%")
    x[x == "NA%"] <- " - "
    x <- trimws(x)
    return(x)
}


#' Directory each CRDC wave's public-use zip extracts to, newest first.
CRDC_WAVE_DIRS <- c(
  "2023-24" = "2023-24-crdc-data",
  "2021-22" = "2021-22-crdc-data",
  "2017-18" = "2017-18-crdc-data-corrected-05242021",
  "2015-16" = "2015-16-crdc-data"
)

check_crdc_year <- function(year) {
  if (length(year) != 1 || !year %in% names(CRDC_WAVE_DIRS)) {
    stop("Year must be one of: ", paste(names(CRDC_WAVE_DIRS), collapse = ", "))
  }
  invisible(year)
}

#' Canonical CRDC CSV paths per year, relative to `dest_dir`.
#'
#' Single source of truth for the file locations the targets pipeline expects.
#' These MUST match the `enrollment_path`/`le_path` columns in `_targets.R`'s
#' `crdc_data` tibble (asserted by tests/testthat/test-download-paths.R).
#' Pure: computes paths only, touches no filesystem.
#'
#' @param year one of names(CRDC_WAVE_DIRS), e.g. "2023-24".
#' @param dest_dir extraction root (default "tmp/data").
#' @return list(enrollment_path, le_path).
crdc_expected_paths <- function(year, dest_dir = "tmp/data") {
  check_crdc_year(year)
  switch(year,
    "2023-24" = ,
    "2021-22" = list(
      enrollment_path = file.path(dest_dir, CRDC_WAVE_DIRS[[year]], "SCH", "Enrollment.csv"),
      le_path         = file.path(dest_dir, CRDC_WAVE_DIRS[[year]], "SCH", "Referrals and Arrests.csv")
    ),
    "2017-18" = {
      base <- file.path(dest_dir, "2017-18-crdc-data-corrected-05242021",
                        "2017-18 Public-Use Files", "Data", "SCH", "CRDC", "CSV")
      list(enrollment_path = file.path(base, "Enrollment.csv"),
           le_path         = file.path(base, "Referrals and Arrests.csv"))
    },
    "2015-16" = {
      f <- file.path(dest_dir, "2015-16-crdc-data", "Data Files and Layouts",
                     "CRDC 2015-16 School Data.csv")
      list(enrollment_path = f, le_path = f)
    }
  )
}


#' Download and extract CRDC data files
#'
#' Downloads the Civil Rights Data Collection (CRDC) public use files from the
#' U.S. Department of Education website and extracts them to a specified directory.
#' The function handles the different file structures across the three data years
#' (2015-16, 2017-18, 2021-22).
#'
#' @param year Character string specifying the data year. Must be one of:
#'   "2021-22", "2017-18", or "2015-16"
#' @param dest_dir Character string specifying the destination directory where
#'   files will be extracted (default: "tmp/data")
#' @param download_url Character string with the download URL. If NULL (default),
#'   the function will prompt the user to manually download the file from
#'   https://civilrightsdata.ed.gov/data
#' @param zip_file Character string with path to an already-downloaded zip file.
#'   If provided, the function will skip downloading and extract this file instead.
#' @param overwrite Logical indicating whether to overwrite existing files
#'   (default: FALSE)
#'
#' @return A list with two elements:
#'   \item{enrollment_path}{Path to the enrollment CSV file}
#'   \item{le_path}{Path to the law enforcement referrals and arrests CSV file}
#'
#' @details
#' The CRDC data files have different structures across years:
#' \itemize{
#'   \item 2021-22: Files are in SCH/ subdirectory
#'   \item 2017-18: Files are in nested Public-Use Files/Data/SCH/CRDC/CSV/ structure
#'   \item 2015-16: Files are in Data Files and Layouts/ subdirectory, with both
#'         enrollment and law enforcement data in a single file
#' }
#'
#' Note: Due to the large file sizes and the need to accept terms of use on the
#' CRDC website, this function requires manual download of the zip files. Users
#' should:
#' 1. Visit https://civilrightsdata.ed.gov/data
#' 2. Select the appropriate year
#' 3. Download the CSV version of the public use files
#' 4. Provide the path to the downloaded zip file using the zip_file parameter
#'
#' @examples
#' \dontrun{
#' # After manually downloading the 2021-22 data file:
#' paths <- download_crdc_data(
#'   year = "2021-22",
#'   zip_file = "~/Downloads/2021-22-crdc-data.zip"
#' )
#'
#' # Check the extracted file paths
#' print(paths$enrollment_path)
#' print(paths$le_path)
#' }
#'
#' @export
download_crdc_data <- function(year,
                               dest_dir = "tmp/data",
                               download_url = NULL,
                               zip_file = NULL,
                               overwrite = FALSE) {

  # Validate year up front (fail-fast). crdc_expected_paths() re-checks, but the
  # early guard gives a clear error before any directory/extraction work runs.
  check_crdc_year(year)

  # Create destination directory if it doesn't exist
  if (!dir.exists(dest_dir)) {
    dir.create(dest_dir, recursive = TRUE)
    message("Created directory: ", dest_dir)
  }

  # Determine the expected directory name after extraction
  year_dir <- CRDC_WAVE_DIRS[[year]]

  extract_dir <- file.path(dest_dir, year_dir)

  # Check if files already exist
  if (dir.exists(extract_dir) && !overwrite) {
    message("Data directory already exists: ", extract_dir)
    message("Set overwrite = TRUE to re-extract")
  } else {
    # Handle file download/extraction
    if (is.null(zip_file)) {
      # Provide instructions for manual download
      message("\n=== Manual Download Required ===")
      message("Please download the CRDC data files manually:")
      message("1. Visit: https://civilrightsdata.ed.gov/data")
      message("2. Select year: ", year)
      message("3. Download the CSV version of the public use files")
      message("4. Run this function again with the zip_file parameter:")
      message("   download_crdc_data(year = '", year, "', zip_file = 'path/to/downloaded/file.zip')")
      message("\nAlternatively, if you have a direct download URL, provide it via the download_url parameter.")
      stop("Manual download required. See instructions above.")
    }

    # Verify zip file exists
    if (!file.exists(zip_file)) {
      stop("Zip file not found: ", zip_file)
    }

    message("Extracting ", zip_file, " to ", dest_dir)

    # Extract the zip file, then rename the top-level folder to the canonical
    # year_dir name. The zip's internal folder name can differ from the zip
    # filename (e.g. the 2017-18 zip contains "2017-18-crdc-data-corrected-
    # publication 2" rather than "2017-18-crdc-data-corrected-05242021").
    tryCatch({
      zip_entries <- unzip(zip_file, list = TRUE)$Name
      nested <- zip_entries[grepl("/", zip_entries, fixed = TRUE)]
      zip_top <- if (length(nested)) unique(sub("/.*", "", nested))[1] else NA_character_

      unzip(zip_file, exdir = dest_dir, overwrite = overwrite)

      extracted <- file.path(dest_dir, zip_top)
      if (!is.na(zip_top) && nzchar(zip_top) && extracted != extract_dir) {
        file.rename(extracted, extract_dir)
        message("Renamed '", zip_top, "' -> '", year_dir, "'")
      }
      message("Successfully extracted files to: ", extract_dir)
    }, error = function(e) {
      stop("Failed to extract zip file: ", e$message)
    })
  }

  # Canonical paths (single source of truth shared with the targets pipeline).
  paths <- crdc_expected_paths(year, dest_dir = dest_dir)
  enrollment_path <- paths$enrollment_path
  le_path <- paths$le_path

  # Verify files exist
  if (!file.exists(enrollment_path)) {
    warning("Enrollment file not found at expected location: ", enrollment_path)
  }
  if (!file.exists(le_path)) {
    warning("Law enforcement file not found at expected location: ", le_path)
  }

  # Return paths
  result <- list(
    enrollment_path = enrollment_path,
    le_path = le_path,
    extract_dir = extract_dir
  )

  message("\n=== Extraction Complete ===")
  message("Enrollment file: ", enrollment_path)
  message("Law enforcement file: ", le_path)
  message("\nYou can now update the paths in _targets.R to point to these files.")

  return(invisible(result))
}


#' Automatically download CRDC data files from the official website
#'
#' This function attempts to automatically download Civil Rights Data Collection
#' (CRDC) public use files from the U.S. Department of Education website. It tries
#' multiple URL patterns and includes robust error handling with fallback to manual
#' download instructions.
#'
#' @param year Character string specifying the data year. Must be one of:
#'   "2021-22", "2017-18", or "2015-16"
#' @param dest_dir Character string specifying the destination directory where
#'   files will be downloaded and extracted (default: "tmp/data")
#' @param overwrite Logical indicating whether to overwrite existing files
#'   (default: FALSE)
#' @param accept_terms Logical indicating explicit acceptance of CRDC terms of use.
#'   Must be TRUE to proceed with download (default: FALSE)
#' @param timeout Numeric timeout in seconds for download (default: 3600 = 1 hour)
#'
#' @return A list with two elements:
#'   \item{enrollment_path}{Path to the enrollment CSV file}
#'   \item{le_path}{Path to the law enforcement referrals and arrests CSV file}
#'
#' @details
#' This function requires the httr2 package for robust HTTP downloads.
#' Install it with: install.packages("httr2")
#'
#' The function attempts multiple URL patterns to find the correct download link:
#' \itemize{
#'   \item Direct asset URLs
#'   \item Alternative download paths
#'   \item Legacy URL patterns
#' }
#'
#' If automatic download fails, the function provides detailed instructions for
#' manual download and falls back to using the existing download_crdc_data()
#' function for extraction.
#'
#' @examples
#' \dontrun{
#' # Download and extract 2021-22 data
#' paths <- auto_download_crdc_data(
#'   year = "2021-22",
#'   accept_terms = TRUE
#' )
#'
#' # Download all years
#' for (year in c("2021-22", "2017-18", "2015-16")) {
#'   auto_download_crdc_data(year = year, accept_terms = TRUE)
#' }
#' }
#'
#' @export
auto_download_crdc_data <- function(year,
                                    dest_dir = "tmp/data",
                                    overwrite = FALSE,
                                    accept_terms = FALSE,
                                    timeout = 3600) {

  # Validate year parameter
  check_crdc_year(year)

  # Require explicit acceptance of terms
  if (!accept_terms) {
    message("\n=== CRDC Terms of Use ===")
    message("By downloading and using this data, you agree to:")
    message("1. The CRDC terms of use and data use agreement")
    message("2. Proper attribution of the data source")
    message("3. Compliance with all applicable privacy and data protection laws")
    message("\nFull terms available at: https://civilrightsdata.ed.gov/data")
    message("\nTo proceed, call this function with accept_terms = TRUE")
    stop("Terms of use must be explicitly accepted")
  }

  # Check for httr2 package
  if (!requireNamespace("httr2", quietly = TRUE)) {
    message("\n=== Package Installation Required ===")
    message("The httr2 package is required for automated downloads.")
    message("Install it with: install.packages('httr2')")
    message("\nAlternatively, download manually from:")
    message("https://civilrightsdata.ed.gov/data")
    stop("Package 'httr2' is required but not installed")
  }

  # Create destination directory
  if (!dir.exists(dest_dir)) {
    dir.create(dest_dir, recursive = TRUE)
    message("Created directory: ", dest_dir)
  }

  # Define multiple URL patterns to try
  # These are common patterns - actual URLs may vary
  url_patterns <- list(
    "2023-24" = c(
      "https://civilrightsdata.ed.gov/assets/ocr/docs/2023-24-crdc-data.zip"
    ),
    "2021-22" = c(
      "https://civilrightsdata.ed.gov/assets/ocr/docs/2021-22-crdc-data.zip",
      #"https://civilrightsdata.ed.gov/assets/downloads/2021-22-crdc-data.zip",
      #"https://www2.ed.gov/about/offices/list/ocr/docs/2021-22-crdc-data.zip",
      "https://ocrdata.ed.gov/assets/downloads/2021-22-crdc-data.zip"
    ),
    "2017-18" = c(
      "https://civilrightsdata.ed.gov/assets/ocr/docs/2017-18-crdc-data.zip",
      #"https://civilrightsdata.ed.gov/assets/downloads/2017-18-crdc-data-corrected-05242021.zip",
      #"https://www2.ed.gov/about/offices/list/ocr/docs/2017-18-crdc-data-corrected-05242021.zip",
      "https://ocrdata.ed.gov/assets/downloads/2017-18-crdc-data-corrected-05242021.zip"
    ),
    "2015-16" = c(
      "https://civilrightsdata.ed.gov/assets/ocr/docs/2015-16-crdc-data.zip",
      #"https://civilrightsdata.ed.gov/assets/downloads/2015-16-crdc-data.zip",
      #"https://www2.ed.gov/about/offices/list/ocr/docs/2015-16-crdc-data.zip",
      "https://ocrdata.ed.gov/assets/downloads/2015-16-crdc-data.zip"
    )
  )

  urls_to_try <- url_patterns[[year]]

  # Determine zip file name
  zip_filename <- paste0(gsub("-", "", year), "-crdc-data.zip")
  if (year == "2017-18") {
    zip_filename <- "2017-18-crdc-data-corrected-05242021.zip"
  }
  zip_path <- file.path(dest_dir, zip_filename)

  # Check if already downloaded
  if (file.exists(zip_path) && !overwrite) {
    message("Zip file already exists: ", zip_path)
    message("Proceeding to extraction...")
  } else {
    message("\n=== Attempting Automated Download ===")
    message("Year: ", year)
    message("Destination: ", zip_path)
    message("\nThis may take several minutes for large files...")
    message("File sizes: 2021-22 (~500MB), 2017-18 (~800MB), 2015-16 (~1.5GB)")

    download_success <- FALSE
    last_error <- NULL

    # Try each URL pattern
    for (i in seq_along(urls_to_try)) {
      url <- urls_to_try[i]
      message("\nAttempt ", i, "/", length(urls_to_try), ": ", url)

      tryCatch({
        # Create request with httr2
        req <- httr2::request(url) |>
          httr2::req_user_agent("R CRDC Analysis Pipeline (Educational Research)") |>
          httr2::req_timeout(timeout) |>
          httr2::req_retry(max_tries = 3, max_seconds = 120)

        # First check if URL exists with HEAD request
        message("  Checking URL availability...")
        head_resp <- tryCatch({
          httr2::req_method(req, "HEAD") |>
            httr2::req_perform()
        }, error = function(e) NULL)

        if (!is.null(head_resp) && httr2::resp_status(head_resp) == 200) {
          message("  ✓ URL is accessible, starting download...")

          # Perform the actual download
          httr2::req_perform(req, path = zip_path)

          # Verify file was downloaded and has content
          if (file.exists(zip_path) && file.info(zip_path)$size > 1000000) {
            message("  ✓ Download successful!")
            message("  File size: ", round(file.info(zip_path)$size / 1024^2, 1), " MB")
            download_success <- TRUE
            break
          } else {
            message("  ✗ Downloaded file is too small or corrupt")
            if (file.exists(zip_path)) file.remove(zip_path)
          }
        } else {
          message("  ✗ URL not accessible (HTTP ",
                  if (!is.null(head_resp)) httr2::resp_status(head_resp) else "error", ")")
        }

      }, error = function(e) {
        message("  ✗ Error: ", conditionMessage(e))
        last_error <- e
      })
    }

    # If all attempts failed, provide manual download instructions
    if (!download_success) {
      message("\n", strrep("=", 70))
      message("AUTOMATED DOWNLOAD FAILED")
      message(strrep("=", 70))
      message("\nAll automatic download attempts were unsuccessful.")
      message("This may be due to:")
      message("  • Changed URL structure on the CRDC website")
      message("  • Network connectivity issues")
      message("  • Firewall or proxy restrictions")
      message("  • Website maintenance or temporary unavailability")
      message("\n=== MANUAL DOWNLOAD REQUIRED ===")
      message("Please download the file manually:")
      message("1. Visit: https://civilrightsdata.ed.gov/data")
      message("2. Select year: ", year)
      message("3. Click 'Download CSV' for the public use files")
      message("4. Save the zip file to: ", dest_dir)
      message("5. Run this command:")
      message("   download_crdc_data(")
      message("     year = '", year, "',")
      message("     zip_file = '", zip_path, "',")
      message("     dest_dir = '", dest_dir, "'")
      message("   )")
      message(strrep("=", 70))

      stop("Automated download failed. Please download manually (see instructions above).")
    }
  }

  # Extract using the existing function
  message("\n=== Extracting Files ===")
  result <- download_crdc_data(
    year = year,
    dest_dir = dest_dir,
    zip_file = zip_path,
    overwrite = overwrite
  )

  return(invisible(result))
}
