# CRDC School Arrest Rate Estimates — API & Data

Bayesian small-area estimates of school-based arrest rates (CRDC, 2015–16 /
2017–18 / 2021–22 / 2023–24). Query without running the models.

The estimates are published in releases, and every release stays available.
Add `release=2025.1` to a request to pin it, or leave it off for the latest;
`/api/v1/releases` lists them. The white paper describes release 2025.1, which was
vetted for it. The latest, 2026.1, is an update that adds 2023–24 and revises the
earlier years. Its estimates are preliminary, because they have not yet been vetted
the same way: pin `release=2025.1` for the paper's numbers. The data dictionary lists
what changed and the release's known limits.

Use the cards above to reach the live API, interactive Swagger docs, the
agent-facing `llms.txt` guide, or the bulk Hugging Face dataset. See
**Data dictionary** (top nav) for column definitions, code lists, and sample
restrictions.

Cite: Knowles & Miller 2025, and name the release you used. Supported by AERA/NSF
(NSF-DRL #1749275).
