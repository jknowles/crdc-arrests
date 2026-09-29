---
name: crdc-2122-arrest-outliers
description: "Derby KS and DeKalb IL 2021-22 arrest counts are likely reporting errors, kept as reported; tracked in Gitea #22"
metadata:
  node_type: memory
  type: project
  originSessionId: e3de54b2-4b2a-4c9c-841b-4de0bf6f2441
  modified: 2026-09-29T22:51:28.584Z
---

Derby (KS) and DeKalb CUSD 428 (IL) report 2021-22 arrests about equal to their
referrals (2,092/2,091 and 2,197/2,198), then 3 and 78 in 2023-24. Chicago goes from 1
arrest to 479 while its referrals hold steady. Jared reviewed the #10 QA on 2026-09-29.
He judged the state moves normal and kept the outliers as reported. Earlier Civilytics
posts had already flagged Derby as a likely outlier; DeKalb's same pattern surfaced in
this QA.

**Why:** the values stay in the model data, and the 2021-22 ones are in the pooled sample.
Changing that treatment would need its own decision record.

**How to apply:** don't filter or cap these LEA-years without a decision record. Gitea
#22 documents outliers systematically, and #13's 2026.1 data notes name these three.
Related: [[crdc-nyc-missing-from-models]].
