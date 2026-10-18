# The CmdStan make/local this pipeline needs, and the flags that break it.
# REPRODUCIBILITY.md ("CmdStan compiler flags") records why. Base R only: setup.R
# sources this before renv has restored any package (#44).

#' The lines setup.R writes to $(cmdstan_path())/make/local. Threading is the only
#' non-default setting the models need: brms fits with threads = threading(NTHREADS).
CMDSTAN_MAKE_LOCAL <- c("STAN_THREADS=true", "CXXFLAGS += -Wno-deprecated-declarations")

#' Flags recorded crashing the NUTS sampler on full-data fits, as patterns.
CMDSTAN_BANNED_FLAGS <- c("-march=native", "-mtune=native", "-ffast-math", "-Ofast",
                          "STAN_CPP_OPTIMS\\s*=\\s*(true|TRUE)")

#' What is wrong with a make/local, one message per problem; empty when it is
#' fine. Comments are ignored, so a make/local that documents a removed flag
#' passes.
cmdstan_make_local_problems <- function(lines) {
  code <- trimws(sub("#.*$", "", lines))
  problems <- character(0)
  if (!any(grepl("^STAN_THREADS\\s*=\\s*(true|TRUE)$", code))) {
    problems <- c(problems, "STAN_THREADS=true is not set, so the threaded models cannot run.")
  }
  for (flag in CMDSTAN_BANNED_FLAGS) {
    if (any(grepl(flag, code))) {
      problems <- c(problems, sprintf(
        "%s is set; it crashed the NUTS sampler on full-data fits.",
        sub("\\\\s\\*=.*$", "=TRUE", flag)))
    }
  }
  problems
}
