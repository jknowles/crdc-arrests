# Boot the plumber API in a background R process and wait for /health.
# `env` is the container environment to run under (RELEASES, API_DATA_DIR, or
# API_DB_PATH). Returns the base URL; the process is killed when `frame` exits.
start_api <- function(port, env, frame = parent.frame()) {
  api_dir <- normalizePath(file.path("..", ".."))  # api/
  rp <- callr::r_bg(function(env, port, api_dir) {
    setwd(api_dir)                 # plumber.R sources "R/" relative to cwd
    do.call(Sys.setenv, env)
    plumber::pr_run(plumber::pr("plumber.R"), host = "127.0.0.1", port = port)
  }, args = list(env = env, port = port, api_dir = api_dir))
  withr::defer(rp$kill(), envir = frame)

  base <- sprintf("http://127.0.0.1:%d", port)
  for (i in 1:100) {
    res <- tryCatch(httr2::req_perform(httr2::request(paste0(base, "/api/v1/health"))),
                    error = function(e) NULL)
    if (!is.null(res) && httr2::resp_status(res) == 200) return(base)
    if (!rp$is_alive()) break
    Sys.sleep(0.2)
  }
  stop("API did not boot: ", paste(rp$read_all_error_lines(), collapse = "\n"))
}

# GET (or another method) without throwing on 4xx/5xx.
get_raw <- function(base, path, method = "GET", headers = list()) {
  req <- httr2::request(paste0(base, path))
  req <- httr2::req_method(req, method)
  if (length(headers)) req <- do.call(httr2::req_headers, c(list(req), headers))
  req <- httr2::req_error(req, is_error = function(resp) FALSE)
  httr2::req_perform(req)
}

skip_if_no_server_deps <- function() {
  skip_on_cran()
  testthat::skip_if_not_installed("callr")
  testthat::skip_if_not_installed("httr2")
}
