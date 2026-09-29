# Project status

> Between the compass markers is generated. Edit the sources, not this.

<!-- compass:begin -->
<!-- compass:board -->

## Where this stands

Release 2026.1 adds the 2023-24 CRDC and brings New York City in through the crosswalk, with missing reports kept out of the arrest counts. The data preparation is built, checked, reviewed and merged: the pipeline now asserts every wave's national totals, and 2023-24 matches OCR's 33,910 students arrested. Next is the model run on euler (#11), with the API vintages work (#12) running alongside it. Two 2021-22 districts whose arrest counts look like data-entry errors stay in the data as reported and will be documented in #22.

## Ready to work on next

- **#12** API vintages: add a release parameter serving 2025.1 and 2026.1 · `ws/api` — nothing is blocking it
- **#3** Enhancement: district-level (TOTAL) estimates endpoint on crdc-api · `ws/api` — nothing is blocking it
- **#5** Enhancement: support a 90% interval on the estimates API · `ws/api` — nothing is blocking it
- **#22** Analyze and document outlier LEA-years in CRDC arrest counts · `ws/data` — nothing is blocking it
- **#11** Set up euler and run the 2026.1 models, draws and NYC city aggregate · `ws/models` — waiting on a person, not on other work

## Blocked

- **#13** Publish release 2026.1 and update docs · `ws/release` — waiting on #11 (Set up euler and run the 2026.1 models, draws and NYC city aggregate), #12 (API vintages: add a release parameter serving 2025.1 and 2026.1)

## Later, deliberately

- **#21** district_dim leaves 221 BIE and territory LEAs with no state · `ws/api` — set aside on purpose
- **#6** Design session: modeled imputation for missing CRDC reports (-5/-6) · `ws/models` — set aside on purpose

## Workstreams

| Stream | Commits since | Open | Debt | Owes docs |
|---|---|---|---|---|
| CRDC and CCD ingest and cleaning | 0 | 1 | 0 | no |
| Bayesian models and draws | 0 | 2 | 0 | no |
| Estimates API and docs site | 0 | 4 | 0 | no |
| Published artifacts: HF dataset, tags, stages | 0 | 1 | 0 | no |
| Paper, supplement, reports and posts | 0 | 0 | 0 | no |

## Recent decisions

- [0001](decisions/0001-reserve-codes-in-crdc-arrest-and-referral-cells.md) Reserve codes in CRDC arrest and referral cells · 2026-09-29

## CI

![deploy-api](https://gitea.civilytics.org/jared/crdc-arrests/actions/workflows/deploy.yml/badge.svg?branch=main)
![test](https://gitea.civilytics.org/jared/crdc-arrests/actions/workflows/test.yml/badge.svg?branch=main)

<details>
<summary>Dependency graph and detail</summary>

```mermaid
graph TD
  I11["#11 Set up euler and run the 2026.1 models, draws a…"]
  I12["#12 API vintages: add a release parameter serving 2…"]
  I13["#13 Publish release 2026.1 and update docs"]
  I11 --> I13
  I12 --> I13
  class I11 ready;
  class I12 ready;
  class I13 blocked;
  classDef ready fill:#dafbe1,stroke:#2da44e,color:#1f2328;
  classDef blocked fill:#ffebe9,stroke:#cf222e,color:#1f2328;
```

- Marker: `095e5cc3` (2026-09-29)
- Commits since: 2
- Open issues: 8

</details>

<!-- compass:end -->
