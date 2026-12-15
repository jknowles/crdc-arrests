# Project journal

Append-only, newest first. **Entries are never edited** — the value of this file is
that it records what was believed at the time, including the parts that turned out
wrong. Where things stand *today* is in `STATUS.md`, which is generated.

Four lines per entry. The analysis belongs in the issue or the decision record; this
file carries the reasoning and the pointers.

- **Why** — the driver. The one line git cannot reconstruct later.
- **Obligates** — issues this change created elsewhere. Numbers, not prose.
- **Refs** — commits, issues, decision records.

---

## 2026-12-15 · release · demo app moved to 2023-24; draws mirror hardened

**Why:** crdc-demo named no release, so when 2026.1 became the API's default on October 18, the app began reading it and its shared links and one-year models broke unnoticed for eight weeks. The app now pins its release; a later release needs a matching change there.
**Obligates:** #53 (an interrupted model download is later read as complete)
**Refs:** #48, PR #52, Civilytics/crdc-demo#1 and PR #2 (23928dc)

## 2026-10-18 · writing · 2025.1 reports render again; first render no longer rate-limited

**Why:** the white paper, supplement and social posts must keep reproducing 2025.1, the release the paper was vetted against. But local renders read whatever `export/` held, and since #9 the supplement had been running 2026.1's district collapse on 2025.1 data. A frozen copy of 2025.1's collapse in the report helpers reproduces it exactly; editing the pipeline function instead would have refit every model.
**Obligates:** #48 (mirror hardening, from review)
**Refs:** #42, #44, PRs #46 #47, d8d4e65, 8d4a23a, a7b059b, 8a315fa, aa7549f; GitHub at f40c455

## 2026-10-18 · release · 2026.1 published as a preliminary update; 2025.1 stays the paper's release

**Why:** 2026.1 adds 2023-24 and New York City and stops counting unreported schools as zero, but it has not been vetted the way 2025.1 was for the white paper. So it ships as a preliminary update, and 2025.1 stays the release to cite. DeKalb's m3 estimate from the refit draws is 311 (#38), not the 310 in decision 0003.
**Obligates:** #13 (closes once jaredknowles.com PR #81 merges and the docs site, HF card and API carry 78bf40e), #42, #43, #44
**Refs:** #38, PRs #39 #40 #41, a9ecb4a, 78bf40e, HF tag civilytics-crdc-arrests-2026.1, deploy-api run 2969, decisions 0002 and 0003

## 2026-10-16 · release · release string set once, pooled inputs renamed, euler rebuilt

**Why:** the 2026.1 tag can't change once published, so the release string, the staged file names and the stages upload had to be right first. The citation stays the white paper, because the 2026.1 estimates are preliminary.
**Obligates:** #13 (three docs items, comment 12081), #38 (the QA table predates the m3 refit; blocks #13)
**Refs:** #37 (9cc887f), 7220f89, 0c5ec0e, roborev job 412

## 2026-10-12 · models · 2026.1 models run and NYC row added; publishing waits on #27

**Why:** The euler run finished with no divergences, but `unified_m3_mod` has not fully converged (R-hat up to 1.042, bulk ESS 98). The outlier screen shows that m3's one intercept per district carries a bad year into every wave: DeKalb's 2023-24 m3 estimate is 312 against 2 observed. Whether to publish, refit or flag is Jared's call, so #13 waits on #27.
**Obligates:** #27 (blocks #13); #29 (roborev findings on the aggregate SQL); #13 carries the docs for the smaller draws DB, the NYC citywide row and the core-count trap on rebuilds.
**Refs:** #11, #12, #22, PRs #24 #25 #26 #28, 5551706, 072a386, a47d4ce, 6eaf96b, 0f659af

## 2026-09-29 · data · CI now runs the reshape tests; outliers go to #22

**Why:** CI never installed tidyr, so testthat skipped all 15 CRDC reshape tests, including #9's reserve-code tests; PR #19's green run did not cover them. Jared judged the 2023-24 state moves normal and kept the Derby and DeKalb 2021-22 outliers as reported, to be documented rather than changed.
**Obligates:** #22 (outlier analysis); #13's docs list now names the three outliers.
**Refs:** #10, #20, #22, 1443de6, 744e621

## 2026-09-29 · data · 2026.1 prep built; QA tables up for review in #20

**Why:** `validate_le()` asserted nothing and the descriptives printed NA after #9, so both had to work before the QA could be trusted. Derby (KS) and DeKalb (IL) report about 2,100 arrests in 2021-22, equal to their referrals, and those values are in the pooled sample; Jared decides before the euler run.
**Obligates:** Jared reviews `data/qa/` and merges #20; the euler transfer moved to #11; #21 (BIE, DoDEA and territory LEAs have no state).
**Refs:** #10, #20, f6f4b97, d8ea213, 18330fa, dd092ee, 8a612b8, decision 0001 (`pm/decisions/0001-reserve-codes-in-crdc-arrest-and-referral-cells.md`)

## 2026-09-29 · data · Missing CRDC reports no longer count as zero arrests

**Why:** schools under action plans or force certification counted as schools with no arrests, including all of NYC in 2015-16 and 2017-18. Checking the plan against the data showed that a 2023-24 `-3` is usually a hidden zero, which the school's own instance count settles.
**Obligates:** #10 (fix the descriptives templates before QA), #13 (data dictionary and models docs, listed there), #6 (question 7: m5's referral covariate).
**Refs:** #9, PR #19, 04339ab, 6de58e8, f9b7983, decision 0001 — Reserve codes in CRDC arrest and referral cells (`pm/decisions/0001-reserve-codes-in-crdc-arrest-and-referral-cells.md`)

## 2026-09-29 · data · 2023-24 wave in; NYC brought in through the crosswalk

**Why:** 2026.1 needs the 2023-24 CRDC, and scoping found NYC missing from every published wave, because CRDC and CCD file its schools under different IDs.
**Obligates:** documentation listed on #13; #9 must merge before any model run. roborev is paused, so the session's commits are queued for review, not reviewed.
**Refs:** #7, #8, PR #14, PR #15, PR #16, pm/plans/2026-09-29-crdc-2023-24-release-2026.1.md
