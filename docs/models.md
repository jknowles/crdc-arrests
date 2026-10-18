# Models

Release 2026.1 fits ten models to two samples. Every model is binomial,
`ARRESTS | trials(stu_enroll)`, with an intercept for each district (`LEAID`) and each
state (`LEA_STATE`).

## Samples

Both samples come from `restrict_model_data()` (`R/funs.R`), applied to the LEA
collapse of `combined_model_data`.

- **Recent year** (`recent_data`): 2023-24 alone, the wave `RECENT_YEAR` names in
  `R/crdc_waves.R`. m1 and m2 fit it.
- **Pooled** (`three_year_data`): all four waves, 2015-16, 2017-18, 2021-22 and
  2023-24. m3 to m5 fit it. The target keeps its 2025.1 name, because renaming it would
  refit every model; its staged file is `multiyear_data.parquet`.

## Sample restrictions

- Schools whose highest grade offered is 7 or above, collapsed to the district by race
  and sex. The collapse sums the cells that reported, over those cells' enrollment
  (decision 0001, `pm/decisions/0001-reserve-codes-in-crdc-arrest-and-referral-cells.md`).
- RACE in {AM, BL, HI, WH} and SEX in {F, M}. TOTAL is not modeled.
- At least 30 students in the district's arrest-reporting cells (`total_enroll`, summed
  over every race and sex). Puerto Rico is excluded.
- A row needs reported arrests and enrollment above zero, so a district-year with no
  reporting cell is not in either sample.
- Arrests are capped at `stu_enroll` and referrals at `ref_enroll`.
- `referral_rate` and `total_referrals` enter on the `log1p` scale.
- m2, m4 and m5 take `referral_model_data()`, which drops the rows missing a referral
  covariate the model uses. In 2026.1, m2 drops none. m4 and m5 drop 8 district-years in
  the pooled sample that have no referral rate, and m5 drops one more whose referral
  total is missing. `data/qa/referral_model_drops.csv` lists them.

## Models to run

The default models are `unified_m2` and `stratified_m2`.

### Unified

One model fit to every race-by-sex cell:

1. Recent year: `RACE*SEX + (1|LEAID) + (1|LEA_STATE)`
2. Recent year: `RACE*SEX + referral_rate + (1|LEAID) + (1|LEA_STATE)`
3. Pooled: `YEAR + RACE*SEX + (1|LEAID) + (1|LEA_STATE)`
4. Pooled: `YEAR + RACE*SEX + referral_rate + (1|LEAID) + (1|LEA_STATE)`
5. Pooled: `YEAR + RACE*SEX + referral_rate + total_referrals + (1|LEAID) + (1|LEA_STATE)`

### Stratified

One model per race and sex, so each specification is eight fits:

1. Recent year: `1 + (1|LEAID) + (1|LEA_STATE)`
2. Recent year: `referral_rate + (1|LEAID) + (1|LEA_STATE)`
3. Pooled: `YEAR + (1|LEAID) + (1|LEA_STATE)`
4. Pooled: `YEAR + referral_rate + (1|LEAID) + (1|LEA_STATE)`
5. Pooled: `YEAR + referral_rate + total_referrals + (1|LEAID) + (1|LEA_STATE)`

The pooled models give each district one intercept across all four waves, so a
misreported year moves the district's estimate in every wave. The
[data dictionary](api/data-dictionary.md#likely-reporting-errors-kept-as-reported)
shows what that does to DeKalb CUSD 428 in 2023-24.

## Sampling and convergence

Every fit runs four chains. Unified m2 to m5 and stratified m4 and m5 set
`adapt_delta = 0.875` and `max_treedepth = 12`; the other four use brms's defaults of
0.8 and 10. Iterations are set per model in `_targets.R` from the shared `NITER` of
3,500, and brms takes half of them as warmup. Unified m4 and m5 and stratified m3 to m5
also keep every second post-warmup draw (`thin = 2`). `unified_m3_mod` runs 10,000 iterations with 2,000
warmup, in its own target (decision 0002). The
[data dictionary](api/data-dictionary.md#convergence) reports each fit's R-hat, ESS
and BFMI for 2026.1, and names the five `unified_m3` intercepts above R-hat 1.01
(decision 0003).

## New York City's citywide row

The models fit New York City as its 33 geographic districts. The citywide row
(`LEAID 3620580`) is never modeled: `R/summarize_draws.R` sums the districts' draws
per draw, then summarizes the sums, as the state totals are built.

## Postprocessing

The `posterior_db` target writes 500 predicted draws per model and cell to a DuckDB
file, `export/db/crdc_arrests.duckdb`, which `api_db` and `draws_parquet` read. It calls
`process_all_targets()` (`R/postprocess.R`) with the fitted model objects:

```r
process_all_targets(
  model_objects = list(unified_m1_mod = unified_m1_mod, ...),  # all ten fits
  recent_year = RECENT_YEAR,
  ndraws = 500,
  db_path = "export/db/crdc_arrests.duckdb",
  memory_limit = sprintf("%dGB", duckdb_mem_limit_gb()),
  threads = 6,
  temp_dir = "tmp/duckdb_spill"
)
```

`recent_year` is the YEAR stamped on the m1 and m2 draws, which have no YEAR term. The
2026.1 draws DB is 7.1 GB, 1,456,422,000 rows, with no indexes.
