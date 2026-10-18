# CRDC Arrests — Data Stages & Artifact Provenance

This map explains the **stages** of the pipeline and the **published artifacts**
emitted at each stage, so you can reproduce any document/figure without the
multi-day model run. It complements the API
[data dictionary](api/data-dictionary.md) (which documents the API summary
tables + draws).

All published artifacts live on the Hugging Face dataset
**`civilytics/crdc-school-arrest-rates`**, one tag per data release. The latest is
`civilytics-crdc-arrests-2026.1`. The documents in this repository read
`civilytics-crdc-arrests-2025.1`, the release the white paper describes, through
`crdc_path()` (see [`REPRODUCIBILITY.md`](../REPRODUCIBILITY.md)): set
`CRDC_ARTIFACTS=export` to read locally (owner), or leave the default `hf://…` (new
user; big objects cache on first use).

## Pipeline stages → artifacts

```mermaid
flowchart TD
  CSV["CRDC + CCD source CSVs<br/>(tmp/data/)"] --> PROC["enrollment / referral processing<br/>(R/funs.R)"]
  XW["CRDC-NCES crosswalk<br/>(data/crdc_ncessch_crosswalk.csv)"] --> PROC
  PROC --> MD["model_data_{y2324,y2122,y1718,y1516}<br/>schenrollraw_, lerefs_, popcounts_,<br/>full_crdc_data_, ccd_sch_geo_, ccd_dist_geo_"]
  MD --> COMB["combined_model_data<br/>combined_sch_data"]
  COMB --> RESTR["recent_data / three_year_data<br/>(restrict_model_data: enroll cap)"]
  RESTR --> FITS["brms fits:<br/>unified_m1..m5 + stratified_m1..m5"]
  FITS --> DRAWS["posterior_db -> predicted_draws<br/>(7.1 GB DuckDB, owner-only)"]
  DRAWS --> PARQUET["parquet/ shards (1.7 GB)"]
  DRAWS --> SUMM["summary.duckdb<br/>(arrest_summary / state_summary / district_dim)"]

  %% published staged intermediates (Subsystem 3)
  RESTR -.publish.-> SI["stages/inputs/*.parquet"]
  COMB  -.publish.-> SI
  MD    -.publish.-> SC["stages/crdc/*.parquet"]
  FITS  -.publish.-> SD["stages/diagnostics/{model_stats,hmc_diagnostics}.parquet"]
  FITS  -.publish (unified only).-> SM["stages/models/unified_m*.qs2 (6.5 GB)"]
  DRAWS -.already public.-> PARQUET
  DRAWS -.already public.-> SUMM

  classDef owner fill:#f2ede4,stroke:#923d00;
  classDef pub fill:#e6f0ea,stroke:#1f6f70;
  class DRAWS owner;
  class SI,SC,SD,SM,PARQUET,SUMM pub;
```

Solid arrows are the compute pipeline (owner-side; the `_targets/` store + 7.1 GB
draws DB never ship). Dashed arrows are the **published** artifacts a new user
downloads. Sizes are release 2026.1's.

## Artifact catalog

### `stages/inputs/` — model-input frames (135 MB)

| Artifact | Source target | Grain | Consumed by |
|---|---|---|---|
| `multiyear_data.parquet` | `three_year_data$data` | LEA × YEAR × RACE × SEX (four waves pooled, restricted) | white paper, supplement, social |
| `recent_data.parquet` | `recent_data$data` | LEA × RACE × SEX (2023-24 restricted) | white paper, supplement, social |
| `combined_model_data.parquet` | `combined_model_data` | school × YEAR × RACE × SEX (four waves combined) | supplement, social |
| `combined_sch_data.parquet` | `combined_sch_data` | school × YEAR (CCD, four waves) | social |

`multiyear_data.parquet` is the pooled sample. 2025.1 names the same file
`three_year_data.parquet`, because it pooled three waves; the target keeps that name, and
the documents, which read 2025.1, read that file.

### `stages/crdc/` — raw/intermediate CRDC (355 MB)

| Artifact (×4 years where suffixed) | Source target | Consumed by |
|---|---|---|
| `full_crdc_data_{y2324,y2122,y1718,y1516}.parquet` | `full_crdc_data_*` | white paper (y2122), supplement, social |
| `model_data_{…}.parquet` | `model_data_*` | supplement, annual/model descriptives |
| `popcounts_{…}.parquet` | `popcounts_*` | supplement |
| `schenrollraw_{…}.parquet` | `schenrollraw_*` | supplement |
| `lerefs_{…}.parquet` | `lerefs_*` | supplement |
| `ccd_sch_geo_{…}.parquet` | `ccd_sch_geo_*` | supplement |
| `ccd_dist_geo_{…}.parquet` | `ccd_dist_geo_*` | annual/model descriptives |

### Columns added in 2026.1

`model_data_*` and `combined_model_data` (school grain):

| column | meaning |
|---|---|
| `NCESSCH` | the NCES school ID the school joins CCD on |
| `crdc_leaid`, `crdc_lea_name` | the LEA CRDC reported. For New York City's schools `LEAID` is the CCD geographic district; every other school keeps CRDC's LEAID |
| `arr_enroll`, `ref_enroll` | enrollment of the cells that reported arrests, and referrals |

`SCHID` is character in every staged file.

`multiyear_data` and `recent_data` (LEA grain):

| column | meaning |
|---|---|
| `stu_enroll` | enrollment of the cells that reported arrests: the models' binomial trials. Unchanged for an LEA where every cell reported |
| `enroll_all` | every student |
| `ref_enroll` | enrollment of the cells that reported referrals |
| `share_enroll_reported` | `stu_enroll / enroll_all` |
| `referral_rate`, `total_referrals` | on the `log1p` scale, as the models take them. `total_referrals` is NA for an LEA-year with any referral cell missing |

The rules for reserve codes, which decide which cells count as reported, are in the
[data dictionary](api/data-dictionary.md#reserve-codes-and-missing-reports) and decision
0001.

### Joining CRDC to CCD

CRDC schools join CCD through the CRDC Appendix K crosswalk, vendored as
`data/crdc_ncessch_crosswalk.csv` with its sources in
`data/crdc_ncessch_crosswalk_sources.csv`. A direct COMBOKEY = `ncessch` join loses New
York City, which CRDC files as one LEA (`3620580`) and CCD lists as 33 geographic
districts.

| wave | CRDC schools | matched directly | recovered by crosswalk | unmatched | NYC matched |
|---|---|---|---|---|---|
| 2023-24 | 97,094 | 94,382 | 1,651 | 1,061 | 1,590 of 1,597 |
| 2021-22 | 98,010 | 95,254 | 1,651 | 1,105 | 1,582 of 1,590 |
| 2017-18 | 97,632 | 93,864 | 1,421 | 2,347 | 1,362 of 1,603 |
| 2015-16 | 96,360 | 92,658 | 1,413 | 2,289 | 1,356 of 1,637 |

- About 200 to 290 non-NYC schools a wave match a CCD school in another LEA. They
  keep their CRDC LEAID.
- Head Start and pre-K programs filed against a host school's NCES ID are not joined:
  40 to 112 a wave.
- `data/qa/crosswalk_match.csv` holds the table above and the Head Start count
  (`skipped_sibling`).

### `stages/diagnostics/` — model diagnostics (small)

| Artifact | Source | Notes | Consumed by |
|---|---|---|---|
| `model_stats.parquet` | `calculate_model_stats()` over all 10 models | per-model convergence/runtime stats; `model_id` + registry `model_label` ("Unified (m#)" / "Stratified (m#)"); stratified models contribute their per-group rows | white paper, supplement (model-stats tables) |
| `hmc_diagnostics.parquet` | unified fits' sampler diagnostics | divergences / max-treedepth / E-BFMI per unified model | supplement (HMC fallback) |

### `stages/models/` — unified fits (6.5 GB, optional)

| Artifact | Source target | Notes |
|---|---|---|
| `unified_m{1..5}.qs2` | `unified_m{1..5}_mod` | the 5 unified brms fits; let `supplement.qmd` run **live** `check_hmc_diagnostics()`. `unified_m3.qs2` is 3.9 GB, because its refit keeps 32,000 draws (decision 0002). Stratified fits (`stratified_*`, about 20 GB stored) are **not** shipped — their stats come from `model_stats.parquet`. |

2025.1 also carries `pooled_m{1..5}.qs2`, the same unified fits under their name from
before the unified/stratified rename. Nothing reads them, and 2026.1 does not carry
them.

### Already public (Subsystem 1)

| Artifact | Notes |
|---|---|
| `parquet/` shards (1.7 GB) | raw posterior draws, 1,830 shards partitioned `model_id/YEAR/LEA_STATE`; the docs' `predicted_draws` view reads these |
| `summary.duckdb` (325 MB) | API summary tables (`arrest_summary`, `state_summary`, `district_dim`, `models`, `meta`) |

## Naming note (unified vs stratified)

The published `model_id` keys are `unified_*` (one model fit to the whole
dataset, all student groups together) and `stratified_*` (one model per student
group). Subsystem-3 artifacts display these as "Unified (m#)" / "Stratified (m#)"
via the model registry (`R/model_registry.R`), the single source of truth for the
model vocabulary, so the keys, the data contract, and the white-paper prose all
agree.

## Reproduction download sizes

The documents read 2025.1:

- **Core** (all docs; diagnostics from the table): `stages/` data (<300 MB) +
  `parquet/` (1.4 GB) ≈ **~1.7 GB**.
- **+ live unified diagnostics**: add `stages/models/` (~2.9 GB) ≈ **~4.6 GB**.

The same downloads from 2026.1 are about 2.2 GB, and 8.8 GB with the unified fits.

Versus the owner-side cost this avoids: the `_targets/` store, the draws DB (7.1 GB in
2026.1) and the model run (22 h 40 min for 2026.1 on 24 cores, plus 17 h 37 min to
refit m3).
