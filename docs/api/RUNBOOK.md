# Draws API — Launch Record

Status: **launched and live**, confirmed 2026-07-07. This document records
what was done; see "Re-launch / re-deploy" at the bottom for the steps to
repeat after a model re-run or a `data_release` bump.

Locked decisions: HF dataset **public** (container fetches `summary.duckdb`
with no auth); `data_release` = `civilytics-crdc-arrests-2025.1`; API at
`crdc-api.civilytics.org`; docs at `pages.civilytics.org/crdc-arrests`;
default model `unified_m2`. Remotes: `origin` is Gitea, which holds every branch
and pull request and runs the deploy. A separate `github` remote takes `main` only,
and pushing it is a release.

## A. Code landed
- [x] `feature/draws-api` merged to `main` (GitHub and Gitea in sync).

## B. Data artifacts built
- [x] `export/api/crdc_api.duckdb` (summary) and `export/parquet/` (shards)
  built via `tar_make(names = c("api_db", "draws_parquet"))` from the 69 GB
  source DB.
- [x] Validated: `arrest_summary`/`state_summary` row counts, geo-match ~1.0,
  ordered intervals, DB size in the expected 150–300 MB range.

## C. Published to Hugging Face (public)
- [x] `civilytics/crdc-school-arrest-rates` dataset created, **public**.
- [x] `summary.duckdb` published via `Rscript scripts/publish_db.R`.
- [x] `parquet/` shards published via `Rscript scripts/publish_hf.R`.
- [x] Dataset card confirmed (citation, license, schema link, DuckDB-over-HF
  usage snippet).

## D. Deployed (Gitea Action → SWAG)
- [x] Gitea Actions enabled; `.gitea/workflows/deploy.yml` builds the image,
  sets `DATA_URL` from the public HF `summary.duckdb`, deploys via docker
  compose on the docker-socket runner.
- [x] SWAG proxy-conf (`crdc-api.subdomain.conf`) live; `crdc-api.civilytics.org`
  resolves via the existing DNS-only `*.civilytics.org` wildcard.
- [x] `curl https://crdc-api.civilytics.org/api/v1/health` → 200, confirmed
  2026-07-07.
- [x] Cloudflare edge caching (Gitea issue #1), live 2026-08-09: dedicated
  proxied `crdc-api` A record (overrides the DNS-only wildcard for just this
  host); zone SSL/TLS mode confirmed Full (strict); Cache Rule
  `crdc-api.civilytics.org/api/*` → respect origin `Cache-Control`.
  `/health` stays uncached via `no-store`.
- [x] Error responses fixed to carry `Cache-Control: no-store` instead of the
  immutable success header (Gitea issue #4) — required before the Cache Rule
  above was safe to enable, since Cloudflare honours origin directives and
  would otherwise pin 404s/500s at the edge for a year.

## E. Docs published to Gitea Pages
- [x] `docs/api/` (index.md + data-dictionary.md) rendered through the branded
  template in `docs/api/site/` and published to
  `civilytics.org/crdc-arrests` (branded, repeatable) — superseding the
  original one-off manual `pandoc` invocation. The publish step itself is
  Civilytics site-deployment tooling and is not part of this repo.
- [x] Landing page links resolve: API base, Swagger, llms.txt, HF dataset,
  data dictionary. Confirmed 2026-07-07
  (`https://pages.civilytics.org/crdc-arrests/` → 200).

## F. End-to-end verification (confirmed 2026-07-07)
- [x] `GET /api/v1/health` → `{"status":"ok"}`.
- [x] `GET /api/v1/` → success envelope with `data_release`, `docs`,
  `openapi`, `llms` links.
- [x] `GET /api/v1/llms.txt` → agent guide with R/Python/DuckDB snippets.
- [x] `https://huggingface.co/datasets/civilytics/crdc-school-arrest-rates` →
  public, 200.
- [x] `https://pages.civilytics.org/crdc-arrests/` → 200.

## Post-launch
- [x] GitHub repo is public (`https://github.com/jknowles/crdc-arrests` → 200).
- [x] Release tag `civilytics-crdc-arrests-2025.1` exists.

---

## Re-launch / re-deploy (a new `data_release`)

A release is built in two phases: ingest and prep on efron, then the models, draws
and published artifacts on euler (see `REPRODUCIBILITY.md`, "Two phases on two
machines"). At the handoff, commit and push `_targets/meta/meta`, and let Nextcloud
finish syncing `_targets/objects`.

1. **Set the release** as `DATA_RELEASE` in `R/data_release.R`, before the run whose
   numbers will differ. It is the only place the tag is set, and an existing tag is
   never reused or moved.
2. **Build on euler** in `tmux` under `caffeinate`, with the run's settings — for
   2026.1, `CRDC_CORES=24 CRDC_NTHREADS=3 CRDC_DUCKDB_CAP_GB=32`. Commit
   `_targets/meta/meta`; `tar_outdated()` should then be empty.
3. **Upload the dataset card** before tagging, so the tag carries it:
   `hf upload civilytics/crdc-school-arrest-rates docs/hf-dataset-card.md README.md --repo-type=dataset`.
4. **Publish:** `Rscript scripts/publish_all.R` prints the uploads and the tag; rerun
   it with `--execute`. It mirrors `export/parquet/` and `export/stages/` to `main`,
   deleting files that are gone locally, uploads `summary.duckdb`, and creates the
   tag. It stops if the API DB's `meta.data_release` is not `DATA_RELEASE`. It needs
   the `hf` CLI (`uv tool install huggingface_hub` on euler) and a write token from
   `hf auth login`.
5. **Write the change notes** for the release in `api/release_notes.json`. They say
   which earlier years' numbers moved, and why.
6. **Redeploy, after the tag exists.** The container fetches each release's
   `summary.duckdb` from its tag when it starts. A release whose tag is missing fails
   the fetch, the health check fails, and the API stays down. Add the release to the
   Gitea Actions variable `RELEASES`, for example `2025.1,2026.1`. Leave
   `DATA_URL_TEMPLATE` unset to use the default Hugging Face template in
   `deploy/docker-compose.yml`; the old `DATA_URL` secret is no longer read. Then
   merge the pull request that changes `api/**`, or run the `deploy-api` workflow by
   hand. Re-run the step F checks, and confirm that `GET /api/v1/releases` lists the
   new release as latest.
7. **Purge the Cloudflare cache** once, because unpinned responses are cached for up to
   a day.
8. **Publish the docs site** with `Rscript scripts/publish_docs.R` if `docs/api/*.md`
   changed.
9. **Release to GitHub** with `git push github`, which publishes `main`. Jared does this,
   or an agent when he asks.
