# 1. Reserve codes in CRDC arrest and referral cells

**Date:** 2026-09-29
**Status:** accepted

## Context

Release 2025.1 read every CRDC reserve code in the arrest and referral cells as zero
arrests. Schools under an action plan (`-5`) or force certification (`-6`) counted as
schools with no arrests: New York City in 2015-16 and 2017-18, 157 schools in 2023-24,
and 446 in 2021-22. The 2026.1 plan settled that these are missing, not zero (#9).

Checking the plan against the data turned up two things it had not priced in.

- **`-3` in 2023-24.** The code means a skip-logic failure (2023-24 User's Manual,
  5.4.1.1): the submission system asked for fields it should have skipped, or skipped
  fields it should have asked for. It appears in 1,762 schools across 897 LEAs, nearly
  always in a few race-by-sex cells of a school whose other cells read `-9`. Read as
  missing, it would have made most of those LEAs partial reporters.
  2023-24 is the first wave to publish the ARRS-1 and ARRS-4 instance counts. The
  2021-22 form collected ARRS-4 as optional, but no 2021-22 public file carries it.
  OCR's validation rules require instances to be at least the students counted: ARRS_RC4
  to RC6 for arrests and RC1 to RC3 for referrals (2023-24 Appendix Workbook, sheet G).
  Of the 90,931 schools without a `-3` that report zero arrest instances, none reports
  an arrested student.
- **Arrests and referrals go missing separately.** In 2021-22, 33 schools report
  arrests in full but have referrals missing. The model-data filter dropped any row
  without a referral rate from every model, including m1 and m3, which do not use
  referrals.

## Decision

- **Only `-9` is a zero.** Every other reserve code in an arrest or referral cell is
  missing, in every wave. That covers `-3`, `-5`, `-6`, `-7`, `-10` through `-13` and
  any code not yet seen.
- **`-3` is zero where the school's own instance count says so.** If the school
  reports 0 or `-9` instances for the cell's disability group and type, the cell is 0.
  Otherwise it is missing. Only 2023-24 has instance counts, so `-3` is missing in
  every earlier wave. This reads the school's own report; nothing is imputed.
- **Missingness is per school, race and sex cell.** A missing cell leaves both the
  count and the denominator. A school that reports some cells and not others still
  contributes the cells it reported. A cell with a positive count and no known
  enrollment is missing too. No current wave has one; enrollment coded `-9` is zero
  students, as before.
- **Arrests and referrals have separate denominators.** At the LEA level `stu_enroll`
  is the enrollment of the cells that reported arrests. It is the models' binomial
  trials and the API's rate denominator. `ref_enroll` is the enrollment of the cells
  that reported referrals, `enroll_all` counts every student, and
  `share_enroll_reported` is `stu_enroll / enroll_all`.
- **Arrests are kept when referrals are missing.** m1 and m3 fit on every LEA subgroup
  that reported arrests. m2, m4 and m5 take `referral_model_data()`, which drops only
  the rows missing a covariate that model uses.
- **An LEA with any referral cell missing has no `total_referrals`.** The outcome and
  `referral_rate` are both per reporting student. `total_referrals` is a raw count
  with no denominator, so a partial total would enter m5 as a low-referral district.
  Those LEA-years drop out of m5 only. Scaling the partial total up would assume the
  missing schools resemble the reporting ones, which is imputation (#6).

## Consequences

- In 2023-24, 4,923 of 4,942 `-3` cells resolve to zero, in 1,755 schools. 19 cells
  stay missing. National arrests come to 33,910, OCR's published figure.
- In 2021-22, a race-by-sex cell whose disability group with or without IDEA is
  missing has no known total. 2 of OCR's 34,846 arrests drop out that way.
- Published numbers move in every wave, not only 2023-24. This needs the 2026.1 change
  notes (#13).
- `stu_enroll` in the published data now means reporting enrollment. For LEAs where
  every cell reported, it is unchanged. The data dictionary has to say so (#13).
- `total_enroll`, which applies the 30-student model cap, sums reporting cells. A
  partial LEA can fall under the cap it used to clear.
- About 120 LEA-years have some but not all referral cells missing: 103 in 2021-22,
  10 in 2017-18, 4 in 2015-16 and 3 in 2023-24, counted by CRDC LEA before the grade
  and enrollment filters. They leave m5. A covariate of referrals per reporting
  student would keep them, but it changes what m5 means, so it is parked as a
  separate model question.
- m2, m4 and m5 can fit on fewer LEA subgroups than m1 and m3. No step in the pipeline
  compares models by loo, so nothing breaks, but a comparison added later has to fit
  on a common sample.
- The descriptive report templates sum `ARRESTS` without `na.rm`, and will print NA
  for 2026.1 until they are fixed (#10).
- Imputing the missing cells remains its own design session (#6).

## Invariant

In an arrest or referral cell, only `-9` or a `-3` backed by the school's zero instance count may become 0; every rate sums reporting cells over those same cells' enrollment, and a count with no denominator (`total_referrals`) is NA unless every cell reported.
