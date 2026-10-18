# Project status

> Between the compass markers is generated. Edit the sources, not this.

<!-- compass:begin -->
<!-- compass:board -->

## Where this stands

Release 2026.1 is published on Hugging Face, the API and the docs site. The API serves 2025.1 and 2026.1 side by side and answers from 2026.1 by default. 2026.1 is a preliminary update: it adds 2023-24 and New York City and treats unreported schools as missing, while 2025.1 remains the release the white paper describes and the one to cite. What remains for #13 is the announcement on jaredknowles.com (PR #81) and republishing the docs, the card and the API's notes with today's review corrections. Review turned up three follow-ups: local renders of the 2025.1 documents are broken (#42), the publish scripts' safety checks have gaps (#43, set aside for later), and `setup.R` builds CmdStan with flags that crash the sampler (#44).

## Ready to work on next

- **#42** Local renders of the 2025.1 documents fail now that export/ holds 2026.1 · `ws/writing` — nothing is blocking it; something is currently wrong
- **#44** setup.R builds CmdStan with the flags REPRODUCIBILITY.md says crash the sampler · `ws/data` — nothing is blocking it; something is currently wrong
- **#3** Enhancement: district-level (TOTAL) estimates endpoint on crdc-api · `ws/api` — nothing is blocking it
- **#5** Enhancement: support a 90% interval on the estimates API · `ws/api` — nothing is blocking it
- **#13** Publish release 2026.1 and update docs · `ws/release` — waiting on a person, not on other work

## Later, deliberately

- **#43** Close the gaps in the publish guards · `ws/release` — set aside on purpose
- **#29** Harden the citywide-aggregate SQL: ID padding, shared keys, one missing test · `ws/models` — set aside on purpose
- **#21** district_dim leaves 221 BIE and territory LEAs with no state · `ws/api` — set aside on purpose
- **#6** Design session: modeled imputation for missing CRDC reports (-5/-6) · `ws/models` — set aside on purpose

## Workstreams

| Stream | Commits since | Open | Debt | Owes docs |
|---|---|---|---|---|
| CRDC and CCD ingest and cleaning | 0 | 1 | 0 | no |
| Bayesian models and draws | 0 | 2 | 1 | no |
| Estimates API and docs site | 3 | 3 | 0 | no |
| Published artifacts: HF dataset, tags, stages | 3 | 2 | 1 | no |
| Paper, supplement, reports and posts | 0 | 1 | 0 | no |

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

- Marker: `77ce2993` (2026-10-16)
- Commits since: 11
- Open issues: 9

</details>

<!-- compass:end -->
