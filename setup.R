#!/usr/bin/env Rscript
# One-time environment bootstrap for the CRDC arrests pipeline.
# Run once from a fresh clone:  source("setup.R")  (or: Rscript setup.R)
# Restores the locked R library, installs/points to CmdStan 2.37.0, and runs
# sanity checks. Does NOT fit any models — see scripts/smoke-pipeline.sh for that.

message("== CRDC pipeline setup ==")
source("R/cmdstan_setup.R")   # base R: the make/local the models need, and the flags that break them

## 1. Restore the locked R package library --------------------------------
if (!requireNamespace("renv", quietly = TRUE)) {
  install.packages("renv", repos = "https://cloud.r-project.org")
}
message("[1/3] renv::restore() — restoring locked library (may take a while on first run)")
renv::restore(prompt = FALSE)

## 2. Install / verify CmdStan 2.37.0 -------------------------------------
message("[2/3] CmdStan 2.37.0")
if (!requireNamespace("cmdstanr", quietly = TRUE)) {
  install.packages("cmdstanr",
                   repos = c("https://stan-dev.r-universe.dev", getOption("repos")))
}
have_cmdstan <- tryCatch(!is.null(cmdstanr::cmdstan_version(error_on_NA = FALSE)),
                         error = function(e) FALSE)
if (!have_cmdstan) {
  # Stock build plus threading, written to make/local before the one build.
  cmdstanr::install_cmdstan(version = "2.37.0", cpp_options = as.list(CMDSTAN_MAKE_LOCAL))
} else {
  message("    CmdStan already present: ", cmdstanr::cmdstan_path())
  make_local <- file.path(cmdstanr::cmdstan_path(), "make", "local")
  problems <- cmdstan_make_local_problems(
    if (file.exists(make_local)) readLines(make_local, warn = FALSE) else character(0))
  if (length(problems)) {
    message("    WARNING: ", make_local, ":")
    for (p in problems) message("             ", p)
    message("             Set it to these lines, then run cmdstanr::rebuild_cmdstan():")
    for (l in CMDSTAN_MAKE_LOCAL) message("               ", l)
    message("             REPRODUCIBILITY.md, 'CmdStan compiler flags', explains why.")
  }
}

## 3. Sanity checks --------------------------------------------------------
message("[3/3] sanity checks")
stopifnot(requireNamespace("tarchetypes", quietly = TRUE))   # pipeline can be sourced
local({
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  stopifnot(DBI::dbGetQuery(con, "SELECT 1 AS ok")$ok == 1)   # DuckDB round-trip
})
ok_edu <- requireNamespace("educationdata", quietly = TRUE)  # CCD pulls (non-fatal)
if (!ok_edu) message("    NOTE: educationdata not available — CCD directory pulls will fail.")

# Quarto CLI — needed only for render targets (supplement, white_paper, etc.).
# Model fitting and data targets do not require Quarto.
q_path <- tryCatch(quarto::quarto_path(), error = function(e) NULL)
if (is.null(q_path)) {
  message("    WARNING: Quarto CLI not found.")
  message("             Render targets (supplement, white_paper, social_media_posts, etc.)")
  message("             will fail mid-pipeline. Install from https://quarto.org and ensure")
  message("             it is on PATH before running tar_make() or render-artifacts.sh.")
  message("             Data prep and model-fitting targets do NOT require Quarto.")
} else {
  message("    Quarto: ", q_path)
}

message("== Setup complete. Validate with: scripts/smoke-pipeline.sh ==")
