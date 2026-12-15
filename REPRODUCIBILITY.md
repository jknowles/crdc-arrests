# Reproducing the CRDC Arrests Pipeline

This document lets a newcomer reproduce the pipeline from source and sets honest
expectations about the compute involved.

## Toolchain

| Component | Version | Notes |
|-----------|---------|-------|
| R | 4.6.0 | pinned via `renv.lock` |
| R packages | see `renv.lock` | restored with `renv::restore()` |
| CmdStan | 2.37.0 | installed separately (renv cannot capture it) |
| Quarto CLI | ≥ 1.4 | installed separately; required to render any `.qmd` |
| Hardware (full run) | ≥ 24 cores, ≥ 128 GB RAM | see sizing below |

## System prerequisites

Several R packages compile C/C++/Fortran code against system libraries. Install
these before running `setup.R`. The list is derived from the compiled packages in
`renv.lock` (gdtools, sf, s2, igraph, mvtnorm, openssl, magick, …).

### macOS (Homebrew)

```bash
brew install pkg-config cairo gdal openssl gettext gcc
```

> **gfortran note:** Homebrew installs `gfortran` to `/opt/homebrew/bin/gfortran`,
> but R's build system expects it at `/opt/gfortran/bin/gfortran`. Add the
> following to `~/.R/Makevars` (create the file if it does not exist):
>
> ```makefile
> FC = /opt/homebrew/bin/gfortran -arch arm64
> F77 = /opt/homebrew/bin/gfortran -arch arm64
> FLIBS = -L/opt/homebrew/lib/gcc/current -lgfortran -lquadmath -lm
> LDFLAGS = -L/opt/homebrew/opt/gettext/lib
> ```

> **PKG_CONFIG_PATH note:** Homebrew installs keg-only packages (openssl, cairo)
> outside the default pkg-config search path. Add the following to `~/.Renviron`:
>
> ```
> PKG_CONFIG_PATH=/opt/homebrew/lib/pkgconfig:/opt/homebrew/share/pkgconfig:/opt/homebrew/opt/openssl@3/lib/pkgconfig:/opt/homebrew/opt/cairo/lib/pkgconfig:/opt/homebrew/opt/gdal/lib/pkgconfig:/opt/homebrew/opt/gettext/lib/pkgconfig
> ```

> **gettext and nlme notes** (from the 2026.1 setup on an Apple Silicon Mac):
>
> - `data.table` and `nlme` need Homebrew gettext's headers to compile, because the
>   R 4.6.0 installer's `/opt/R/arm64` has none. Add
>   `CPPFLAGS += -I/opt/homebrew/opt/gettext/include` to `~/.R/Makevars`, beside the
>   gfortran lines above. A file named by `R_MAKEVARS_USER` replaces `~/.R/Makevars`
>   rather than adding to it, so a separate file needs the gfortran lines as well.
> - The lockfile's `nlme` 3.1-168 compiles Fortran, so it needs the gfortran setup
>   above. The 2026.1 machine had no gfortran and used the `nlme` 3.1-169 that ships
>   with R 4.6.0 instead. brms imports `nlme` but does not use it when sampling.

### Linux (Ubuntu / Debian)

```bash
sudo apt install \
  pkg-config \
  libcairo2-dev \
  libgdal-dev libgeos-dev libproj-dev \
  libssl-dev \
  libfontconfig1-dev \
  libmagick++-dev \
  gfortran
```

> `libmagick++-dev` is optional — without it, `cv_apply_branding()` degrades to
> theme-only (no logo stamping on figures). All other packages are required.

### CmdStan compiler flags

Keep `$(cmdstanr::cmdstan_path())/make/local` **minimal**. The only non-default
setting the models need is threading:

```makefile
# Threading for reduce_sum / map_rect (brms fits with threads = threading(NTHREADS))
STAN_THREADS=true
CXXFLAGS += -Wno-deprecated-declarations
```

Then run `cmdstanr::rebuild_cmdstan()` once to recompile the CmdStan utilities.
`STAN_THREADS=true` has to be in `make/local` when CmdStan 2.37.0 is built: a CmdStan
built without it cannot fit the models' threaded chains, so rebuild after adding it.

> #### ⚠️ Do NOT add aggressive optimisation flags
>
> Hand-tuned "speed" flags caused **SIGSEGV crashes inside the NUTS sampler**
> (`generate_transitions`) on full-data runs, surfacing as
> `Fitting failed. Unable to retrieve the metadata.` All three of the following
> were tried on Apple Silicon and **each crashes** — remove them and rebuild:
>
> | Flag | Why it breaks |
> |------|---------------|
> | `-ffast-math` / `-Ofast` | Breaks the IEEE NaN/Inf semantics the sampler needs to reject divergent proposals. `-fno-finite-math-only` does **not** make it safe (it also enables unsafe reassociation, reciprocal-math, no-signed-zeros). |
> | `-march=native -mtune=native` | M-series codegen miscompiled the sampler's virtual dispatch → bad-pointer segfault. |
> | `STAN_CPP_OPTIMS=TRUE` | Enables `-flto=full -fstrict-vtable-pointers -fwhole-program-vtables`, which can corrupt vtables under LTO → same crash signature. |
>
> The stock CmdStan build is already `-O3` and is the configuration the Stan team
> tests. Prefer it. **A reduced smoke run does NOT catch this** — the crash only
> appears once full-data sampling reaches an extreme gradient during warmup
> (~6 min in), so always validate a real full-data fit, not just
> `CRDC_DEV_MODE=true`. If you want to chase M-series performance later, re-add
> **one** flag at a time and confirm a clean full fit after each.

### Quarto CLI

Every report in this project is a Quarto document (`.qmd`), and the pipeline's
render targets (`white_paper`, `supplement`, `social_media_posts`,
`model_descriptives_*`, `annual_report_*`) shell out to the **Quarto
command-line tool**. The `quarto` R package is only a thin wrapper — it does not
bundle the CLI — so without the standalone binary on `PATH` those targets fail
mid-pipeline with `Quarto command-line tools path not found`.

> **It is a hard prerequisite for `tar_make()`**, not just for standalone
> renders: the render targets are part of the default pipeline, so a missing
> Quarto CLI aborts the run after the (multi-day) modeling stage completes.
> `setup.R` checks for it and warns early; install it before running anything.

Install the standalone CLI (do **not** rely on the copy bundled inside an IDE
such as Positron/RStudio — that is not on the system `PATH` and other tools
won't find it):

```bash
# macOS
brew install quarto

# Linux (Debian/Ubuntu) — download the latest .deb from quarto.org
#   https://quarto.org/docs/get-started/
sudo dpkg -i quarto-*-linux-amd64.deb
```

Verify it resolves from both the shell and R:

```bash
quarto --version
Rscript -e 'quarto::quarto_path()'   # should print the binary path, not NULL
```

## One-time setup

```r
# from a fresh clone, in R at the project root:
source("setup.R")   # renv::restore() + install_cmdstan(2.37.0) + sanity checks
```

`setup.R` restores the locked package library, installs/points to CmdStan 2.37.0
with the `make/local` above, and runs sanity checks (tarchetypes loads, CmdStan
resolves, DuckDB round-trips, and the Quarto CLI is found — a missing Quarto warns
here rather than failing the render targets mid-run). When CmdStan is already
installed, `setup.R` leaves it alone but warns if its `make/local` lacks
`STAN_THREADS=true` or sets one of the flags above. The lines and the flag list live
in `R/cmdstan_setup.R`.

## Obtaining the source data

See [`DOWNLOAD_GUIDE.md`](DOWNLOAD_GUIDE.md). `Rscript download_crdc_files.R --auto`
extracts the four CRDC waves to exactly the paths `_targets.R` expects (the
contract is asserted by `tests/testthat/test-download-paths.R`).

The waves are listed once, in `R/crdc_waves.R`. `_targets.R` maps over that list and
derives every per-wave target from it, and `RECENT_YEAR` there names the wave the
recent-year models fit.

The CRDC-to-CCD school crosswalk is vendored in `data/crdc_ncessch_crosswalk.csv`, so
a run does not need to rebuild it. To rebuild it from the 2021-22 and 2023-24 Appendix
Workbooks, run `Rscript data-raw/crdc_crosswalk.R`. It needs `readxl`, which is not in
`renv.lock`.

## Running

```r
library(targets)
tar_make()          # the FULL run — see the warning below
```

### ⚠️ The full run takes about a day

Fitting every unified + stratified Bayesian model is enormous. The 2026.1 run took
**22 h 40 min** on a 32-core, 256 GB Apple Silicon Mac Studio, using 24 cores
(`CRDC_CORES=24 CRDC_NTHREADS=3 CRDC_DUCKDB_CAP_GB=32`). Refitting `unified_m3_mod`
alone with its longer settings took another 17 h 37 min. Six crew workers crashed
during the run and were retried automatically; retried targets rebuild from scratch,
so the outputs are unaffected. (A hypothetical Model 6 was abandoned after 7 days.)
Plan accordingly, and prefer to validate your setup first:

```bash
scripts/smoke-pipeline.sh   # DEV_MODE: builds unified_m1_mod + upstream in minutes
```

### Sizing the run to your machine (MCMC parallelism × RAM)

Peak RAM ≈ (chains running in parallel) × (per-chain data + sampler footprint).
Tune via environment variables (no need to edit `_targets.R`):

| Env var | Default | Effect |
|---------|---------|--------|
| `CRDC_CORES` | physical cores | total cores the pipeline may use |
| `CRDC_NTHREADS` | 4 | threads **per chain** (raise to finish each chain faster with fewer running at once) |
| `CRDC_NCHAINS` | 4 | chains per model |
| `CRDC_DUCKDB_CAP_GB` | 64 | per-instance cap, in GB, on DuckDB's `memory_limit` in the draws and artifact targets. 2026.1 ran with 32 |
| `CRDC_DEV_MODE` | FALSE | `true` → reduced iters + high enrollment cap (smoke) |

Chains run `CRDC_CORES %/% CRDC_NTHREADS` at a time. When that is more than
`CRDC_NCHAINS`, whole models run in parallel, `(CRDC_CORES %/% CRDC_NTHREADS) %/%
CRDC_NCHAINS` of them; otherwise one model runs at a time. At 24 cores the defaults
give 6 chains, so one model at a time on 16 of the 24 cores. Rough guidance:

| Cores | RAM | Suggested settings |
|-------|-----|--------------------|
| 32 | ≥ 128 GB | defaults (`NCHAINS=4`, `NTHREADS=4`): two models at a time |
| 24 | ≥ 128 GB | `CRDC_NTHREADS=3`: two models at a time. The 2026.1 run used this |
| 12-16 | 64 GB | `CRDC_NTHREADS=4`, one model at a time; watch RSS |
| 8 | 32 GB | `CRDC_NTHREADS=8 CRDC_NCHAINS=4` (1 chain at a time) or use `CRDC_DEV_MODE=true` |
| memory pressure | — | lower `CRDC_CORES`, raise `CRDC_NTHREADS`, or raise `enroll_cap` |

**Rebuild with the run's settings.** `CRDC_NTHREADS` and `CRDC_NCHAINS` are part of
every model target's command (`threads = threading(NTHREADS)`, `chains = NCHAINS`,
`cores = NCHAINS`). Rebuilding anything downstream of the models with different values,
or in a shell without them, marks all 10 models outdated and refits them; the same
values make `tar_outdated()` read correctly. `CRDC_CORES` only sizes the worker pools,
so it changes how fast a rebuild runs, not what it rebuilds. For 2026.1, run with
`CRDC_CORES=24 CRDC_NTHREADS=3`.

### Per-stage resource costs (post-modeling artifact build)

Measured on the 2026.1 run:

| Stage | Cost |
|-------|------|
| Draws DB (`posterior_db`) | 28 min; 7.1 GB DuckDB, 1,456,422,000 rows, no indexes |
| Summary API DB (`api_db`) | 11–13 min; 325 MB |
| Parquet export (`draws_parquet`) | 2–3 min, chunked per `model_id`; 1.7 GB |

The three targets bound DuckDB's `memory_limit`, cap threads, and spill to
`tmp/duckdb_spill`. The limit is the smaller of `CRDC_DUCKDB_CAP_GB` and 70% of RAM
divided by the number of DuckDB jobs that can run at once: one for `posterior_db`, and
two for `api_db` and `draws_parquet`, which can run side by side.

`memory_limit` is a spill threshold, not a cap on the process. It bounds DuckDB's
buffers but not results pulled into R or ART indexes, so a process can exceed it:
`api_db` peaked at 53 GiB under a 30 GiB limit in a pre-run test, and with the cap at
16, `draws_parquet` peaked at 45.6 GiB against `api_db`'s 31.8. The targets retain the
DuckDB driver for the connection lifetime (an anonymous driver can be garbage-
collected mid-job → "Invalid connection").

### Two phases on two machines

The 2026.1 release was built in two phases:

1. **Ingest and prep** (everything upstream of the models) on a Linux workstation.
2. **Models, draws and the published artifacts** on the Mac Studio above.

To hand off between them, commit and push `_targets/meta/meta` from the first machine,
let `_targets/objects` and `tmp/data/` finish syncing to the second, then run
`tar_make()` there with the settings above. `tmp/data/` holds the CRDC files the ingest
targets track by their contents, so without it those targets read as outdated. Run long jobs in `tmux`, and on macOS under
`caffeinate`, so that a closed terminal or a sleeping machine does not stop the run.

## Determinism

The global seed is **11213** (`tar_option_set(seed=)`) and every model sets
`seed = 11213`. Results are **statistically reproducible but not bit-for-bit**:
the models sample with threaded Stan (`threads = threading(NTHREADS)`), and
floating-point reduction order across threads varies, so exact draw values differ
run to run while posterior summaries are equivalent.

Rebuilding the API DB from the same draws is exact except for `count_sd`, which can
differ at about 1e-15 relative, because DuckDB's parallel aggregation sums in a
different order. Every other API column matched exactly.

## Provenance & resuming

`targets` caches every step in the `_targets/` store, so an interrupted run
resumes where it stopped: re-run `tar_make()` and only stale/incomplete targets
rebuild. `tar_progress()` / `tar_meta()` report status; logs are under
`_targets/meta/`.

The release a run builds is set once, as `DATA_RELEASE` in `R/data_release.R`;
2026.1's is `civilytics-crdc-arrests-2026.1`. `api_db` writes it into the API DB's
`meta` table. `scripts/publish_all.R` tags the Hugging Face upload with it, and stops
if the API DB is stamped with a different release. The publish mirrors `parquet/` and
`stages/` to the dataset's `main` branch, so a file removed locally is removed from
`main` too; earlier tags keep their files.

---

## Artifact reproduction (Subsystem 3)

The published documents — the white paper, results, applied examples, social
posts and EDA — can be rebuilt **without** the model run, the `_targets/` store, or
the draws DB. They read a small set of **published artifacts** instead, from release
2025.1, the release the white paper describes. The per-wave descriptive reports are
different: the pipeline renders them from the local build in `export/`.

### Where the docs read from — `crdc_path()` + `CRDC_ARTIFACTS`

Every in-scope `.qmd` resolves data through `crdc_path()` (`R/crdc_path.R`), which
returns a URI for a logical artifact path. The base is the `CRDC_ARTIFACTS` env var,
and its default is the 2025.1 tag:
`hf://datasets/civilytics/crdc-school-arrest-rates@civilytics-crdc-arrests-2025.1`.
Small artifacts are read directly from it; **big** ones (the draws parquet tree, the
`stages/models/unified_m*.qs2` fits) cache once into `CRDC_CACHE` (default
`tools::R_user_dir("crdc-arrests","cache")`), one folder per release, so later renders
don't re-download and one release's files are never read as another's.

A model fit cached before December 15, 2026 may be incomplete: an interrupted download
used to be kept and read as if it were whole (#53). If a fit fails to load, delete its
file under `stages/models/` in the cache and it downloads again.

The white paper, supplement and social posts call `crdc_use_report_release()` before
their first read. It sets `CRDC_ARTIFACTS` to the 2025.1 tag for that render, so they
read 2025.1 even when `CRDC_ARTIFACTS=export` and `export/` holds a newer build. The
release is the constant `REPORT_RELEASE` in `R/crdc_path.R`, and
`R/check_read_contract.R` fails the tests if one of the three reads before the call.
Setting `CRDC_ARTIFACTS=export` still points other readers, such as the per-wave
descriptive reports, at the local build.

Reads are native (DuckDB `read_parquet`, `qs2::qs_read`); `crdc_path()` only
resolves a path and lazily caches — it does not wrap the read. The docs are
therefore **standalone-renderable**: `quarto render supplement.qmd` works on a clean
clone with no targets store. They are also wrapped as `cue = "never"` render
targets for pipeline integration.

The white paper also declares PDF and Hugo formats, and its PDF needs a TeX
installation (`quarto install tinytex`). `scripts/render-artifacts.sh` renders every
format a document declares, so on a machine without TeX it stops after the white
paper's HTML; `quarto render white_paper.qmd --to html` renders the HTML alone.

### One-command render

```bash
scripts/cache-artifacts.sh      # (new user) mirror the big artifacts locally, once
scripts/render-artifacts.sh     # render all in-scope docs (or pass specific .qmd)
```

### Per-wave reports render in isolation (parallel-safety)

`model_descriptives_*` and `annual_report_*` are `tar_map` targets that render
the **same** template (`model_descriptives_template.qmd` /
`annual_descriptives_template.qmd`) once per CRDC wave. `targets` dispatches
those branches **concurrently**, and a shared source file is not safe to render
in parallel:

- **Figure outputs** — each template namespaces its figures by wave via
  `knitr::opts_chunk$set(fig.path = ".../<doc>-<suffix>-")` in the setup chunk.
  Without this, every wave wrote the same `export/figures/*.png` and concurrent
  writes produced corrupt PNGs (`IDAT: CRC error`).
- **Quarto intermediates** — Quarto names its intermediates (`<input>.knit.md`,
  `<input>_files/`) after the input file. `render_year_doc()` (`R/paper_figures.R`)
  therefore renders each wave from a per-wave **copy** of the template (kept in
  the project root so relative `source()`/`export/` paths still resolve) and
  cleans the copy up afterward, so the branches never collide.

> **Lesson:** when a `tar_map` (or any parallel loop) renders one shared `.qmd`,
> isolate **both** the figure outputs and Quarto's source-named intermediates per
> branch. Don't serialize the renders to work around it — isolation keeps the
> parallelism. Verify by rendering ≥2 waves concurrently, not one in isolation.

### Cleaning up after a failed run

A crashed `tar_make()` can leave orphaned Stan sampler chains
(`model_<hash>` processes pinning CPU) and half-written figures. Run:

```bash
scripts/kill-stan-chains.sh             # kill orphaned chains + delete corrupt PNGs
scripts/kill-stan-chains.sh --dry-run   # report only, change nothing
```

### Branding on figures

`cv_apply_branding()` (`R/paper_figures.R`) sets the Civilytics ggplot theme
globally and, when **`magick`** is installed (system `libmagick++-dev`), stamps
the Civilytics logo onto every output figure via a knitr `fig.process` hook.
Without `magick` it degrades to theme-only.

### Determinism

Figures inherit the pipeline's global seed (`11213`) and are **statistically
reproducible, not bit-for-bit** (threaded Stan): estimates/intervals match to
floating-point, figure pixels may differ trivially. Figure dimensions/DPI are
pinned in each doc's YAML.

### Download sizes

From release 2025.1:

| What | Size |
|---|---|
| Core (all docs; diagnostics from the table) | **~1.7 GB** (`stages/` <300 MB + `parquet/` 1.4 GB) |
| + live unified-model diagnostics | **~4.6 GB** (adds `stages/models/` ~2.9 GB) |

See [`docs/data-stages.md`](docs/data-stages.md) for the per-artifact provenance map.
