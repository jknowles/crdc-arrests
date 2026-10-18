# Project status

> Between the compass markers is generated. Edit the sources, not this.

<!-- compass:begin -->
<!-- compass:board -->

## Where this stands

Release 2026.1 is built and checked on euler and waits only on the upload. The release string is now set once, in `R/data_release.R`, and the pooled model inputs are staged as `multiyear_data.parquet`. #13 holds the upload, the API redeploy and the docs pass. The upload waits for Jared's go and needs the `hf` CLI installed on euler first. Before the docs quote DeKalb's m3 estimate, #38 rebuilds the outlier table from the refit.

## Ready to work on next

- **#38** Rebuild the outlier QA table from the refit m3 draws before the 2026.1 docs quote it · `ws/data` — nothing is blocking it; something is currently wrong
- **#3** Enhancement: district-level (TOTAL) estimates endpoint on crdc-api · `ws/api` — nothing is blocking it
- **#5** Enhancement: support a 90% interval on the estimates API · `ws/api` — nothing is blocking it

## Blocked

- **#13** Publish release 2026.1 and update docs · `ws/release` — waiting on #38 (Rebuild the outlier QA table from the refit m3 draws before the 2026.1 docs quote it)

## Later, deliberately

- **#29** Harden the citywide-aggregate SQL: ID padding, shared keys, one missing test · `ws/models` — set aside on purpose
- **#21** district_dim leaves 221 BIE and territory LEAs with no state · `ws/api` — set aside on purpose
- **#6** Design session: modeled imputation for missing CRDC reports (-5/-6) · `ws/models` — set aside on purpose

## Workstreams

| Stream | Commits since | Open | Debt | Owes docs |
|---|---|---|---|---|
| CRDC and CCD ingest and cleaning | 3 | 1 | 0 | **yes** |
| Bayesian models and draws | 4 | 2 | 1 | **yes** |
| Estimates API and docs site | 0 | 3 | 0 | no |
| Published artifacts: HF dataset, tags, stages | 2 | 1 | 0 | **yes** |
| Paper, supplement, reports and posts | 0 | 0 | 0 | no |

## Recent decisions

- [0003](decisions/0003-publish-the-m3-refit-with-its-residual-r-hat-disclosed.md) Publish the m3 refit with its residual R-hat disclosed · 2026-10-13
- [0002](decisions/0002-refit-unified-m3-longer-before-publishing-it.md) Refit unified_m3 longer before publishing it · 2026-10-12
- [0001](decisions/0001-reserve-codes-in-crdc-arrest-and-referral-cells.md) Reserve codes in CRDC arrest and referral cells · 2026-09-29

## CI

![deploy-api](https://gitea.civilytics.org/jared/crdc-arrests/actions/workflows/deploy.yml/badge.svg?branch=main)
![test](https://gitea.civilytics.org/jared/crdc-arrests/actions/workflows/test.yml/badge.svg?branch=main)

<details>
<summary>Dependency graph and detail</summary>

```mermaid
graph TD
  I13["#13 Publish release 2026.1 and update docs"]
  I38["#38 Rebuild the outlier QA table from the refit m3…"]
  I38 --> I13
  class I13 blocked;
  class I38 ready;
  classDef ready fill:#dafbe1,stroke:#2da44e,color:#1f2328;
  classDef blocked fill:#ffebe9,stroke:#cf222e,color:#1f2328;
```

- Marker: `f085023f` (2026-10-12)
- Commits since: 12
- Open issues: 7

</details>

<!-- compass:end -->
