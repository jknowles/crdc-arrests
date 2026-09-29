# Project status

> Between the compass markers is generated. Edit the sources, not this.

<!-- compass:begin -->
<!-- compass:board -->

## Where this stands

Release 2026.1 adds the 2023-24 Civil Rights Data Collection and corrects the earlier waves. The 2023-24 wave is in the pipeline. New York City, missing from every published wave because CRDC and CCD number its schools differently, now joins through OCR's crosswalk as 33 geographic districts, with a citywide total built from them. Next is counting action-plan and force-certified reports as missing rather than as zero arrests (#9), then the prep build and QA review on efron (#10), before the models run on euler (#11). Nothing new is published yet: the API and the Hugging Face dataset still serve 2025.1.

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
| CRDC and CCD ingest and cleaning | 6 | 2 | 0 | no |
| Bayesian models and draws | 4 | 2 | 0 | **yes** |
| Estimates API and docs site | 0 | 3 | 0 | no |
| Published artifacts: HF dataset, tags, stages | 2 | 1 | 0 | **yes** |
| Paper, supplement, reports and posts | 1 | 0 | 0 | **yes** |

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

- Marker: `cfd12de6` (2026-09-29)
- Commits since: 11
- Open issues: 8

</details>

<!-- compass:end -->
