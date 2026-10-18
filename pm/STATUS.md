# Project status

> Between the compass markers is generated. Edit the sources, not this.

<!-- compass:begin -->
<!-- compass:board -->

## Where this stands

Release 2026.1 is published on Hugging Face, the API, the docs site, jaredknowles.com and GitHub. It is a preliminary update, and 2025.1 remains the release the white paper describes. The white paper, supplement and social posts render from 2025.1 again, whatever the local build holds (#42). A new user's first render now downloads the 2025.1 draws without running into Hugging Face's request limit, and `setup.R` builds CmdStan the way the models need (#44). Next is #48, which makes that download safe when two renders run at once; the API enhancements #3 and #5 are ready behind it.

## Ready to work on next

- **#48** Harden the draws mirror: concurrent renders, untested downloads, retrying permanent errors · `ws/release` — nothing is blocking it; owed work from an earlier change
- **#3** Enhancement: district-level (TOTAL) estimates endpoint on crdc-api · `ws/api` — nothing is blocking it
- **#5** Enhancement: support a 90% interval on the estimates API · `ws/api` — nothing is blocking it

## Later, deliberately

- **#43** Close the gaps in the publish guards · `ws/release` — set aside on purpose
- **#29** Harden the citywide-aggregate SQL: ID padding, shared keys, one missing test · `ws/models` — set aside on purpose
- **#21** district_dim leaves 221 BIE and territory LEAs with no state · `ws/api` — set aside on purpose
- **#6** Design session: modeled imputation for missing CRDC reports (-5/-6) · `ws/models` — set aside on purpose

## Workstreams

| Stream | Commits since | Open | Debt | Owes docs |
|---|---|---|---|---|
| CRDC and CCD ingest and cleaning | 2 | 0 | 0 | no |
| Bayesian models and draws | 1 | 2 | 1 | no |
| Estimates API and docs site | 1 | 3 | 0 | no |
| Published artifacts: HF dataset, tags, stages | 2 | 2 | 2 | no |
| Paper, supplement, reports and posts | 3 | 0 | 0 | no |

## Recent decisions

- [0003](decisions/0003-publish-the-m3-refit-with-its-residual-r-hat-disclosed.md) Publish the m3 refit with its residual R-hat disclosed · 2026-10-13
- [0002](decisions/0002-refit-unified-m3-longer-before-publishing-it.md) Refit unified_m3 longer before publishing it · 2026-10-12
- [0001](decisions/0001-reserve-codes-in-crdc-arrest-and-referral-cells.md) Reserve codes in CRDC arrest and referral cells · 2026-09-29

## CI

![deploy-api](https://gitea.civilytics.org/jared/crdc-arrests/actions/workflows/deploy.yml/badge.svg?branch=main)
![test](https://gitea.civilytics.org/jared/crdc-arrests/actions/workflows/test.yml/badge.svg?branch=main)

<details>
<summary>Dependency graph and detail</summary>

_Nothing blocks anything else, so there is no graph to draw._

- Marker: `b72f4527` (2026-10-18)
- Commits since: 5
- Open issues: 7

</details>

<!-- compass:end -->
