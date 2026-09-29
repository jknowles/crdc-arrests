# Project status

> Between the compass markers is generated. Edit the sources, not this.

<!-- compass:begin -->
<!-- compass:board -->

## Where this stands

Release 2026.1 is being built. The 2023-24 wave and New York City's schools are in the pipeline. Missing CRDC reports now stay missing instead of counting as zero arrests; that change is in PR #19, waiting to merge. Once it merges, the next step is building the prep data and QA tables on efron (#10), then the model run on euler (#11). The API release parameter (#12) can proceed in parallel.

## Ready to work on next

- **#9** Treat -5/-6 reserve codes as missing, not zero arrests · `ws/data` — nothing is blocking it; something is currently wrong
- **#12** API vintages: add a release parameter serving 2025.1 and 2026.1 · `ws/api` — nothing is blocking it
- **#3** Enhancement: district-level (TOTAL) estimates endpoint on crdc-api · `ws/api` — nothing is blocking it
- **#5** Enhancement: support a 90% interval on the estimates API · `ws/api` — nothing is blocking it

## Blocked

- **#13** Publish release 2026.1 and update docs · `ws/release` — waiting on #11 (Set up euler and run the 2026.1 models, draws and NYC city aggregate), #12 (API vintages: add a release parameter serving 2025.1 and 2026.1)
- **#11** Set up euler and run the 2026.1 models, draws and NYC city aggregate · `ws/models` — waiting on #10 (Build prep targets, QA tables, and hand off to euler)
- **#10** Build prep targets, QA tables, and hand off to euler · `ws/data` — waiting on #9 (Treat -5/-6 reserve codes as missing, not zero arrests)

## Later, deliberately

- **#6** Design session: modeled imputation for missing CRDC reports (-5/-6) · `ws/models` — set aside on purpose

## Workstreams

| Stream | Commits since | Open | Debt | Owes docs |
|---|---|---|---|---|
| CRDC and CCD ingest and cleaning | 1 | 2 | 0 | **yes** |
| Bayesian models and draws | 1 | 2 | 0 | **yes** |
| Estimates API and docs site | 0 | 3 | 0 | no |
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
  I9["#9 Treat -5/-6 reserve codes as missing, not zero…"]
  I10["#10 Build prep targets, QA tables, and hand off to…"]
  I11["#11 Set up euler and run the 2026.1 models, draws a…"]
  I12["#12 API vintages: add a release parameter serving 2…"]
  I13["#13 Publish release 2026.1 and update docs"]
  I11 --> I13
  I12 --> I13
  I10 --> I11
  I9 --> I10
  class I9 ready;
  class I10 blocked;
  class I11 blocked;
  class I12 ready;
  class I13 blocked;
  classDef ready fill:#dafbe1,stroke:#2da44e,color:#1f2328;
  classDef blocked fill:#ffebe9,stroke:#cf222e,color:#1f2328;
```

- Marker: `2a58b810` (2026-09-29)
- Commits since: 3
- Open issues: 8

</details>

<!-- compass:end -->
