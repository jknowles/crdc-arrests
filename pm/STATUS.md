# Project status

> Between the compass markers is generated. Edit the sources, not this.

<!-- compass:begin -->
<!-- compass:board -->

## Where this stands

The 2026.1 models are fitted, and the API database on euler is rebuilt with New York City's citywide estimates summed per draw from its 33 districts (#11, closed). The outlier screen (#26, closing #22) waits on Jared's review. Publishing (#13) is blocked on one decision, #27: the pooled m3 model spreads a district's bad reporting year across all four waves and has not fully converged, so the choice is to publish with that documented, refit, or flag the affected districts. The docs updates for 2026.1 are listed on #13.

## Ready to work on next

- **#3** Enhancement: district-level (TOTAL) estimates endpoint on crdc-api · `ws/api` — nothing is blocking it
- **#5** Enhancement: support a 90% interval on the estimates API · `ws/api` — nothing is blocking it
- **#22** Analyze and document outlier LEA-years in CRDC arrest counts · `ws/data` — nothing is blocking it
- **#27** Decide how the pooled models treat outlier LEA-years, and whether m3 needs a rerun · `ws/models` — waiting on a person, not on other work

## Blocked

- **#13** Publish release 2026.1 and update docs · `ws/release` — waiting on #27 (Decide how the pooled models treat outlier LEA-years, and whether m3 needs a rerun)

## Later, deliberately

- **#29** Harden the citywide-aggregate SQL: ID padding, shared keys, one missing test · `ws/models` — set aside on purpose
- **#21** district_dim leaves 221 BIE and territory LEAs with no state · `ws/api` — set aside on purpose
- **#6** Design session: modeled imputation for missing CRDC reports (-5/-6) · `ws/models` — set aside on purpose

## Workstreams

| Stream | Commits since | Open | Debt | Owes docs |
|---|---|---|---|---|
| CRDC and CCD ingest and cleaning | 2 | 1 | 0 | **yes** |
| Bayesian models and draws | 3 | 3 | 1 | **yes** |
| Estimates API and docs site | 5 | 3 | 0 | no |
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
  I13["#13 Publish release 2026.1 and update docs"]
  I27["#27 Decide how the pooled models treat outlier LEA-…"]
  I27 --> I13
  class I13 blocked;
  class I27 ready;
  classDef ready fill:#dafbe1,stroke:#2da44e,color:#1f2328;
  classDef blocked fill:#ffebe9,stroke:#cf222e,color:#1f2328;
```

- Marker: `64579d2c` (2026-09-29)
- Commits since: 9
- Open issues: 8

</details>

<!-- compass:end -->
