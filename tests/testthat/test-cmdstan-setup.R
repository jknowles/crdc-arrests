# setup.R builds CmdStan with only the make/local lines the models need, and
# warns about an existing build carrying flags that crashed the sampler (#44).

test_that("the make/local setup.R writes passes its own check", {
  expect_equal(cmdstan_make_local_problems(CMDSTAN_MAKE_LOCAL), character(0))
})

test_that("cmdstan_make_local_problems flags the old setup.R build", {
  old <- c("CXXFLAGS += -march=native -mtune=native -DEIGEN_USE_BLAS -DEIGEN_USE_LAPACKE",
           "LDLIBS += -lblas -llapack -llapacke")
  problems <- cmdstan_make_local_problems(old)
  expect_true(any(grepl("STAN_THREADS", problems)))
  expect_true(any(grepl("-march=native", problems, fixed = TRUE)))
  expect_true(any(grepl("-mtune=native", problems, fixed = TRUE)))
})

test_that("flags named only in comments, or switched off, are not problems", {
  documented <- c("# Removed after SIGSEGV crashes:",
                  "#   * -ffast-math, -march=native, STAN_CPP_OPTIMS",
                  "STAN_THREADS=true", "STAN_CPP_OPTIMS=false",
                  "CXXFLAGS += -Wno-deprecated-declarations")
  expect_equal(cmdstan_make_local_problems(documented), character(0))
  expect_length(cmdstan_make_local_problems(c("STAN_THREADS=true", "STAN_CPP_OPTIMS=TRUE")), 1)
})

test_that("setup.R installs CMDSTAN_MAKE_LOCAL and names no banned flag", {
  root  <- normalizePath(file.path("..", ".."))
  lines <- readLines(file.path(root, "setup.R"), warn = FALSE)
  code  <- lines[!grepl("^\\s*#", lines)]
  expect_true(any(grepl("cpp_options = as.list(CMDSTAN_MAKE_LOCAL)", code, fixed = TRUE)))
  expect_false(any(grepl("-march|-mtune|-ffast-math|-Ofast|STAN_CPP_OPTIMS", code)))
})

test_that("REPRODUCIBILITY.md's make/local block is the one setup.R writes", {
  root  <- normalizePath(file.path("..", ".."))
  doc   <- readLines(file.path(root, "REPRODUCIBILITY.md"), warn = FALSE)
  start <- which(doc == "```makefile")[1]
  block <- doc[(start + 1):(start + which(doc[(start + 1):length(doc)] == "```")[1] - 1)]
  expect_equal(block[!grepl("^\\s*#", block) & nzchar(trimws(block))], CMDSTAN_MAKE_LOCAL)
})
