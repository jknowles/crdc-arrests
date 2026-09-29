# Build the 2026.1 prep data, QA tables and euler handoff (issue #10)

*Snapshot written 2026-09-29, at the end of the #9 session. Not maintained. Where it
disagrees with the repo, the repo wins.*

## Your task

Complete Gitea issue **#10** in `jared/crdc-arrests`: step A5 of the 2026.1 release
plan. The work:

- build every pipeline target upstream of the models, on efron;
- produce QA tables for Jared to review;
- turn `validate_le()` into real assertions;
- fix the two descriptives templates that break on the new missing values;
- write `scripts/run-prep.sh`;
- prepare the handoff to euler.

Done means these five things:
1. The prep targets are current.
2. The QA tables exist and Jared has them to review. He approves them before the euler
   run; that step is his.
3. The tests pass.
4. The work is on the `chore/10-prep-qa` branch, pushed to Gitea with a pull request
   open.
5. `_targets/meta/meta` is committed, and Jared has been told what the handoff to
   euler needs.

## Environment

- **Repo:** `/home/jared/code/jared/crdc-arrests`, Gitea `jared/crdc-arrests`.
  - `origin` is Gitea at https://gitea.civilytics.org.
  - A separate `github` remote is for releases. Never push to it.
- **Branch:** `chore/10-prep-qa`, created from `origin/main` at `01a5e46`. It holds only
  this handoff file. Work here.
- **Machine:** efron, a Linux workstation. The Bash tool runs **zsh**, not bash: an
  unquoted `$var` does not word-split.
- **R:**
  - Plain `Rscript` works, with renv activated by `.Rprofile`.
  - Every R call prints "broken symlinks into the cache: foreign, nlme". It is harmless
    so far and not part of this task.
- **CLIs:**
  - `tea` is logged in to Gitea.
  - For CI runs:
    `tea api "/repos/jared/crdc-arrests/actions/runs?limit=3"`.
- **Untracked data:**
  - `_targets/objects`, `_targets/workspaces`, `tmp/` and `export/` are symlinks into
    Nextcloud, via `ncdata`.
  - All four waves' raw CSVs are in `tmp/data/` and read correctly as of 2026-09-29.
  - `ccd_*_y2324` targets fetch CCD 2023 from the Urban Institute API over the network.
- **Read first**, all authoritative:
  - `AGENTS.md`, the project rules;
  - `pm/plans/2026-09-29-crdc-2023-24-release-2026.1.md`, step A5 and the "as built"
    note under A3;
  - `pm/decisions/0001-reserve-codes-in-crdc-arrest-and-referral-cells.md`;
  - `pm/STATUS.md`;
  - issue #10 and its comment (`tea issues 10 --repo jared/crdc-arrests --comments`).

## Current state — verified 2026-09-29

- `main` is at `01a5e46`, the merge of PR #19 (#9, reserve codes as missing). The
  working tree is clean. Both #7 (2023-24 wave) and #8 (NYC crosswalk) are merged.
- PR #19's CI passed. Locally, `scripts/run-tests.sh` passed both suites before the
  merge.
- **54 prep targets are out of date**, and no prep build has run since #7–#9 landed.
  Re-check with:

  ```r
  targets::tar_outdated(names = c("combined_model_data", "three_year_data",
    "recent_data", "district_dim", "stage_crdc", "three_year_data_group",
    "recent_data_group"))
  ```

  They include every per-wave `popcounts`, `lerefs`, `referrals`, `combo`,
  `fullref_data`, `full_crdc_data`, `model_data` and `wave_crosswalk`;
  `ccd_*_geo_y2324`; `crdc_crosswalk`; and the combined targets.
- **Arrest totals from `reshape_le()`** on the real files, over binary-sex cells,
  before the CCD join or grade filter:

  | Wave | Arrested students | OCR's figure |
  |---|---|---|
  | 2023-24 | 33,910 | 33,910 |
  | 2021-22 | 34,844 | 34,846 |
  | 2017-18 | 52,300 | |
  | 2015-16 | 62,020 | |

  The 2021-22 gap is expected; see Traps. Referral totals were **not** checked.
- **What `reshape_le()` logs per wave**, as of 2026-09-29:
  - 2023-24: 8,111 missing-coded cells left NA (`-5`: 8,092, `-3`: 19). 4,923 `-3`
    cells were read as 0 from a zero instance count, in 1,755 schools.
  - 2021-22: 29,660 missing-coded cells.
  - 2017-18: 66,766.
  - 2015-16: 53,093.

## What to do next

Items 1–3 are independent of each other; the QA in step 5 depends on all of them.

1. **Fix the descriptives templates.** This must land before any QA is read.
   - Files: `annual_descriptives_template.qmd` (~lines 86–118) and
     `model_descriptives_template.qmd` (~103–135).
   - The problem: they sum `ARRESTS`, `REFERRALS` and `stu_enroll` with no `na.rm`,
     so they now return NA.
   - The fix: use `sum_reported()` (in `R/funs.R`) for counts, and `arr_enroll` /
     `ref_enroll` as denominators, the way `crdc_lea_collapse()` does.
   - Adding `na.rm = TRUE` alone understates rates, because school-level `stu_enroll`
     counts every student.
   - Write a test first where one is practical. At minimum, render against the
     rebuilt stages.
2. **Turn `validate_le()` (`R/funs.R`) into real assertions.**
   - Its checks are bare expressions whose results are thrown away. It always returns
     `TRUE`.
   - Make it fail the pipeline with `stopifnot()` or `cli::cli_abort()`, naming the
     check.
   - National arrest totals: use 33,910 for 2023-24 and 34,844 for 2021-22 (see
     Traps). Take 17-18 and 15-16 from the table above.
   - Compute referral totals, and don't hard-code a number you have not checked.
   - Sums must ignore NA cells now (`na.rm = TRUE`, or `sum_reported()`).
   - Test first: a test that fails with the current `validate_le`.
3. **Write `scripts/run-prep.sh`.** It names the prep targets explicitly, so the
   efron/euler split is written down.
   - It runs `tar_make(names = c(...))` with the names above, plus `combined_sch_data`,
     `combined_dist_geo` and `enroll_lookup`.
   - `tar_make(names = ...)` builds upstream dependencies itself.
   - Make sure `CRDC_DEV_MODE` is unset. When it is true, the enrollment cap is 5000
     instead of 30.
4. **Run the prep build** with `scripts/run-prep.sh`, in the background, and log to a
   file under `tmp/`.
   - Runtime is **unknown**. It includes a network fetch of CCD 2023.
   - Read the `cli` log lines: crosswalk match counts per wave, reserve codes per wave,
     rows dropped. They feed the QA.
5. **Build the QA tables.** The spec is in the #10 issue body:
   - By state and wave, 2023-24 against 2021-22: schools, schools with arrests, arrests,
     referrals, and the Black/white arrest-rate ratio. Flag moves above ~25%. Florida's
     state agency submitted centrally, so expect movement there.
   - Crosswalk match rates per wave from the `ccd_match_y*` targets, with NYC in
     particular. NYC should appear in 21-22 and 23-24 only; see Traps.
   - `-5`/`-6` LEA-years dropped per wave.
   - Partial LEAs, with their `share_enroll_reported` distribution.
   - Also list the LEA-years that `referral_model_data()` drops from m2/m4, and the
     extra ones it drops from m5. Decision 0001 estimates ~120 LEA-years with partly
     missing referrals, counted before the grade and enrollment filters; report the
     real count.
   - Where the output lives is an open question; see below.
6. **Prepare the euler handoff.**
   - Commit and push `_targets/meta/meta` together with the code. It is tracked in
     git; `_targets/objects` is not.
   - Tell Jared that Nextcloud must finish syncing `_targets/objects` before euler
     starts. You cannot check euler's sync from efron.
7. **Record the session.** At the end, run `/compass:wrap`: a journal entry, the
   board, and issues. Commit format: `type(ws): subject (#10)`.

## Traps and hard-won facts

- **2021-22 national arrests are 34,844, not OCR's 34,846. This is correct.**
  - Missingness is per school, race and sex cell. `ARRESTS` is the sum of the with-IDEA
    and without-disabilities cells.
  - A race-by-sex cell where one of those is `-3` has no known total. 2 arrests sit in
    such cells.
  - `validate_le()` still hard-codes 34846 for 21-22. It never fired, because it
    asserts nothing.
- **Only `-9` is a structural zero** in arrest and referral cells (`crdc_le_value()`).
  - The one exception: a 2023-24 `-3` is 0 when the school reports 0 or `-9` instances
    for that disability group.
  - Enrollment still goes through `crdc_sub()`, where `-9` enrollment reads as zero
    students. That covers ~26,000 cells per recent wave, all with zero counts.
  - Do not make enrollment `-9` missing. An earlier attempt did, and wrongly marked
    ~26,000 structural zeros as missing.
- **`stu_enroll` changes meaning at the LEA level.** In `crdc_lea_collapse()` output it
  is the enrollment of the cells that reported arrests. It is the binomial trials and
  the API's rate denominator. `enroll_all` is every student.
  - At school level, `stu_enroll` is every student. Use `arr_enroll` / `ref_enroll`
    there.
- **`total_referrals` is NA for any LEA-year with a referral cell missing.** This was a
  deliberate choice, recorded in decision 0001. m5 drops those LEA-years; m1–m4 do
  not.
- **NYC.** The Appendix K crosswalk gives NYC geographic-district LEAIDs, with
  `crdc_leaid = 3620580`.
  - NYC's arrest data is all `-5` in 2015-16, and 1,562 of 1,603 schools are `-6` in
    2017-18.
  - Those waves are now missing, so NYC should reach the models in 21-22 and 23-24
    only. If it appears in 15-16 or 17-18 model data, something is wrong.
- **The read contract.** CI runs `check_read_contract()` over every `.qmd` in the repo
  root. Those may not call `tar_read()`, `tar_load()` or the local DuckDB; they read
  published artifacts through `crdc_path()`.
  - So a QA document that reads the targets store cannot be a root-level `.qmd`.
  - The rule is in `AGENTS.md`; the CI step is in `.gitea/workflows/test.yml`.
- **Wave strings.** Do not hard-code "23-24" outside `R/crdc_waves.R`.
  `RECENT_YEAR` is the one source.
- **Logging dropped rows.** Every filter or join that drops rows logs how many and why.
  roborev enforces this rule and decision 0001's invariant, from `.roborev.toml`.
- `scripts/run-tests.sh [filter]` runs both suites. The full run takes a few minutes.

## Do NOT

- **Do not run a full `tar_make()`.** It runs the models, which take a day or more. Only
  the named prep targets are sanctioned by #10. Ask Jared before anything wider.
- Do not run `scripts/smoke-pipeline.sh` here; model work is #11, on euler.
- Do not commit to `main`, merge your own pull request, or `git push github`.
- Do not change what counts as missing, or the `total_referrals` rule. Those are
  settled in decision 0001. A change needs a new decision record that supersedes it.
- Do not edit `white_paper.qmd`, `supplement.qmd` or `R/paper_figures.R`. They are
  pinned to release `2025.1`.
- Do not edit `docs/` for the 2026.1 column meanings yet. That is #13, and the live
  docs describe 2025.1.
- Do not hand-edit `pm/STATUS.md`, or edit past entries in `pm/JOURNAL.md`.
- Do not commit raw CRDC or CCD files, or anything under `tmp/` or `export/`.

## Open questions (Jared decides)

- **Where do the QA tables go, and in what format?** One option is an R script such as
  `scripts/qa-prep.R` that reads the store and writes CSV or HTML under `tmp/qa/`.
  The read contract only covers root `.qmd` files. Ask before choosing.
- **How does euler get `_targets/meta/meta`?**
  - Plan: merge the #10 pull request, then `git pull` on euler.
  - Or: euler checks out the branch.
  - Confirm with Jared. #11 is blocked on #10.
