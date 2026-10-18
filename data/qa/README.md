# Prep QA tables

Checks on the prep build for release 2026.1, reviewed before the models run (#10).
`scripts/qa-prep.R` writes the prep tables from the targets store; rerun it after
`scripts/run-prep.sh`. `scripts/qa-outliers.R` writes the two outlier tables (#22); the
second reads the draws DB as well, so it runs after the models. The pipeline reads
nothing in this directory.

Counts sum reporting cells only, and rates divide by the enrollment of those cells
(decision 0001). A blank cell in a CSV is NA.

| File | One row per | What it shows |
|---|---|---|
| `state_wave_compare.csv` | state | The recent wave against the one before it: schools, schools reporting arrest data, schools with arrests, arrests, referrals, and the Black/white arrest-rate ratio. `_change` columns are proportional moves; `flagged` marks any move above 25%, and `flagged_on` names which. School-level `model_data`, all grades, after the CCD join. |
| `crosswalk_match.csv` | wave | CRDC schools matched to CCD directly by COMBOKEY, recovered through the Appendix K crosswalk, and left unmatched, with NYC's schools separately. |
| `missing_lea_years_summary.csv` | wave | LEA-years (grade 7 and up, as the models see them) with complete, partial or no arrest data; how many of those contain a `-5` or `-6` school, or only `-3` schools; and school counts for each code. No arrest data includes an LEA whose only reporting cells have no students. |
| `missing_lea_years.csv` | LEA-year | LEA-years with no arrest data, which the models drop, with their `-5`/`-6` and `-3` school counts. |
| `partial_leas.csv` | LEA-year | LEA-years where some schools' arrest cells are missing, with the share of enrollment that reported. |
| `partial_leas_share_summary.csv` | wave | The distribution of that share. |
| `referral_model_drops.csv` | LEA-year and model | LEA-years `referral_model_data()` drops: from m2 (recent sample), from m4 and m5 (pooled sample, missing `referral_rate`), and from m5 only (missing `total_referrals`). |
| `nyc_by_wave.csv` | wave | NYC's schools, geographic districts and arrests, and how many of its districts reach each model sample. NYC should reach the samples in 2021-22 and 2023-24 only. A school counts as reporting arrests when a reporting cell has students. |
| `outlier_lea_years.csv` | LEA-year | LEA-years that pass either screen across all four waves: a high rate (at least 50 arrests, and at least 5% of the reporting cells' students), or a jump (the arrest count moves tenfold or more from the previous wave, or to the next, with at least 200 in the larger wave). `flagged_on` names the screens; `arrests_match_referrals` marks arrests within 1% of referrals; `in_pooled_sample` and `in_recent_sample` say which model samples hold it. All-students totals from the LEA collapse, which keeps schools offering grade 7 or higher, as the models see them. A screen names a pattern, not an error: a jump flags both waves, and only one may be wrong. |
| `outlier_lea_years_estimates.csv` | flagged LEA-year and unified model | What each unified model estimates for those LEA-years: arrests summed per draw over the eight modeled race-by-sex cells, then the median and central 95% interval, against the observed arrests in the same cells. Regenerated on 2026-10-18 from the draws of the `unified_m3_mod` refit (#38). |
