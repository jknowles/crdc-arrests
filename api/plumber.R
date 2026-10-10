library(plumber)
# Source handlers/helpers (paths relative to where plumber is run: api/)
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

# One read-only connection per release for the process lifetime: RELEASES from
# API_DATA_DIR, or the single API_DB_PATH when RELEASES is unset (releases.R).
.RELEASES <- load_releases_from_env()
reg.finalizer(environment(), function(e) close_releases(.RELEASES), onexit = TRUE)

#* @apiTitle CRDC School Arrest Rate API
#* @apiDescription Small-area Bayesian estimates of school-based arrest rates from
#*   the Civil Rights Data Collection. Summaries by district and state; raw draws
#*   via Hugging Face. Every data endpoint takes `release` (a data vintage such as
#*   2025.1, or `latest`, the default); GET /api/v1/releases lists them.
#*   Cite: Knowles & Miller 2025.
#* @apiVersion v1

# res$setHeader() appends rather than replaces (plumber does
# self$headers <- c(self$headers, he)), so overriding a header already set by
# an earlier filter requires dropping the old value first.
drop_header <- function(res, name) {
  h <- res$headers
  if (!is.null(h) && length(h)) res$headers <- h[names(h) != name]
  invisible(NULL)
}

set_no_store <- function(res) {
  drop_header(res, "Cache-Control")
  res$setHeader("Cache-Control", "no-store")
}

# A response pinned to a release never changes, so it caches hard -- but the long
# TTL belongs at the CDN (s-maxage), not in browsers (max-age). A response cached
# at the edge can be purged in seconds; one cached in a visitor's browser cannot
# be recalled at all. This previously read `max-age=31536000, immutable`, which
# pinned every response in every client for a year with no revalidation -- so
# responses served during the window before CORS headers were added stayed
# permanently un-fixable from the server side. Cloudflare honors s-maxage for
# edge TTL, so CDN hit rates are unchanged.
CACHE_PINNED <- "public, max-age=600, s-maxage=31536000"
# What `latest` (or no release) answers changes when a release is published, so
# those responses, and the release-independent ones, recheck at the edge daily.
CACHE_LATEST <- "public, max-age=600, s-maxage=86400"

# Global error handler -> 400 for validation errors, 500 otherwise (no internal
# leak). A `@filter` wrapping forward() in tryCatch does NOT catch errors thrown
# inside endpoint handlers (plumber routes those to the error handler set here),
# so validation aborts must be mapped via pr_set_error, not a filter.
#* @plumber
function(pr) {
  pr |> plumber::pr_set_error(function(req, res, err) {
    # null="null" matches the endpoints' @serializer so `data` renders as JSON
    # null (not {}), keeping error envelopes consistent with success envelopes.
    res$serializer <- plumber::serializer_unboxed_json(null = "null")
    set_no_store(res)
    if (inherits(err, "api_bad_request")) {
      res$status <- 400L
      return(err_envelope(conditionMessage(err)))
    }
    res$status <- 500L
    err_envelope("Internal server error.")
  }) |> plumber::pr_set_404(function(req, res) {
    # Unmatched routes still run through the cacheHeaders filter (it applies
    # before routing), so they arrive here already stamped with a long-lived
    # cache value -- never reaching pr_set_error means that stamp is otherwise
    # never corrected.
    res$serializer <- plumber::serializer_unboxed_json(null = "null")
    res$status <- 404L
    set_no_store(res)
    err_envelope("404 - Resource not found.")
  })
}

#* CORS + cache headers (responses are static per release)
#* @filter cacheHeaders
function(req, res) {
  # Allow browser-based clients (e.g., git-pages demo app) to fetch from the API.
  # The CRDC API is read-only and does not handle sensitive user data in requests,
  # so a permissive CORS policy is safe. See: docs/extensions.md for rationale.
  res$setHeader("Access-Control-Allow-Origin", "*")
  res$setHeader("Access-Control-Allow-Methods", "GET, OPTIONS")
  res$setHeader("Access-Control-Allow-Headers", "*")
  res$setHeader("Access-Control-Max-Age", "86400")

  # Handle CORS preflight requests (OPTIONS) before routing to endpoints.
  if (toupper(req$REQUEST_METHOD) == "OPTIONS") {
    res$status <- 204L
    return(list())
  }

  if (grepl("/health$", req$PATH_INFO)) {
    res$setHeader("Cache-Control", "no-store")
  } else {
    # An unknown release is a 400, which the error handler marks no-store.
    pinned <- req$argsQuery$release
    res$setHeader("Cache-Control",
      if (!is.null(pinned) && pinned %in% names(.RELEASES$releases)) CACHE_PINNED
      else CACHE_LATEST)
  }
  plumber::forward()
}

#* Liveness
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/health
function() list(status = "ok")

#* API metadata
#* @param release Data vintage, e.g. 2025.1, or latest (default)
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/
function(release="") {
  rel <- resolve_release(.RELEASES, release)
  release_envelope(rel, list(name="CRDC School Arrest Rate API", docs="/__docs__/",
                   openapi="/openapi.json", llms="/api/v1/llms.txt",
                   releases="/api/v1/releases"),
              meta = list(release_tag = rel$tag, citation = rel$meta$citation))
}

#* Data vintages: each release, its years, default model and change notes
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/releases
function() handle_releases(.RELEASES)

#* Agent-facing plain-text description
#* @serializer text
#* @get /api/v1/llms.txt
function(res) {
  res$setHeader("Content-Type", "text/plain")
  path <- if (file.exists("llms.txt")) "llms.txt" else "api/llms.txt"
  paste(readLines(path, warn = FALSE), collapse = "\n")
}

#* List models
#* @param release Data vintage, e.g. 2025.1, or latest (default)
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/models
function(release="") handle_models(resolve_release(.RELEASES, release))

#* District name/geo lookup
#* @param q Search string (district name, partial)
#* @param state Two-letter state
#* @param limit Max rows (<=1000)
#* @param offset Row offset
#* @param release Data vintage, e.g. 2025.1, or latest (default)
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/districts
function(q="", state="", limit="100", offset="0", release="")
  handle_districts(resolve_release(.RELEASES, release), q, state, limit, offset)

#* LEA-level estimates
#* @param leaid
#* @param state
#* @param race One of AM, BL, HI, WH
#* @param sex One of F, M
#* @param year A school year in the release, e.g. 21-22 (see /api/v1/releases)
#* @param model Model id (default unified_m2)
#* @param interval One of 50, 80, 95 (default 95)
#* @param limit
#* @param page
#* @param release Data vintage, e.g. 2025.1, or latest (default)
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/estimates
function(leaid="", state="", race="", sex="", year="", model="", interval="", limit="100",
         page="0", release="")
  handle_estimates(resolve_release(.RELEASES, release), nz(leaid), nz(state), nz(race),
                   nz(sex), nz(year), nz(model), nz(interval), limit, page)

#* Single district, all demographics
#* @param leaid
#* @param model
#* @param year
#* @param interval
#* @param release Data vintage, e.g. 2025.1, or latest (default)
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/estimates/<leaid>
function(leaid, model="", year="", interval="", release="")
  handle_estimates(resolve_release(.RELEASES, release), leaid, NULL, NULL, NULL,
                   nz(year), nz(model), nz(interval), "1000", "0")

#* State-level estimates
#* @param state
#* @param race
#* @param sex
#* @param year
#* @param model
#* @param interval
#* @param limit
#* @param page
#* @param release Data vintage, e.g. 2025.1, or latest (default)
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/states
function(state="", race="", sex="", year="", model="", interval="", limit="100", page="0",
         release="")
  handle_states(resolve_release(.RELEASES, release), nz(state), nz(race), nz(sex),
                nz(year), nz(model), nz(interval), limit, page)

#* Single state, all demographics
#* @param state
#* @param release Data vintage, e.g. 2025.1, or latest (default)
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/states/<state>
function(state, model="", year="", interval="", release="")
  handle_states(resolve_release(.RELEASES, release), state, NULL, NULL, nz(year),
                nz(model), nz(interval), "1000", "0")

#* Locate raw-draw Parquet shard + DuckDB query (does not stream draws)
#* @param state
#* @param race
#* @param sex
#* @param year
#* @param model
#* @param release Data vintage, e.g. 2025.1, or latest (default); the URL is pinned to its tag
#* @serializer unboxedJSON list(null="null")
#* @get /api/v1/draws
function(state="", race="", sex="", year="", model="", release="")
  handle_draws(resolve_release(.RELEASES, release), nz(state), nz(race), nz(sex),
               nz(year), nz(model))
