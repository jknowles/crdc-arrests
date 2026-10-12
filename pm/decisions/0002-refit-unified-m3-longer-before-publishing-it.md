# 2. Refit unified_m3 longer before publishing it

**Date:** 2026-10-12
**Status:** accepted

## Context

The 2026.1 run on euler (#11) left `unified_m3_mod` short of the usual convergence
targets. 495 of its 17,363 parameters have R-hat above 1.01, the largest is 1.042, and
the lowest bulk effective sample size is 98. The targets are R-hat below 1.01 and bulk
ESS above 400 for four chains (Vehtari et al. 2021, doi:10.1214/20-BA1221). The fit
showed no divergent transitions and no maximum-tree-depth hits, and BFMI was at least
0.71. The other 44 fits peaked at R-hat 1.010–1.022.

The outlier analysis (#22) found a separate problem. m3 gives each district one
intercept across all four waves, so a misreported year moves that district's estimates
in every wave. DeKalb CUSD 428's 2023-24 m3 estimate is 312 against 2 reported.

#27 set out four options: publish as is, drop the outlier district-years and refit
m3–m5, refit m3 longer, or flag the outliers in the API. On 2026-09-29 Jared kept the
Derby and DeKalb 2021-22 values as reported, to be documented rather than changed,
which rules out dropping them. There is no deadline for 2026.1, and Jared wants to
review and analyze the refit himself before anything is published.

Getting m3 right matters beyond this release. The CRDC arrest data are large, sparse
and dominated by rare events, and whatever this refit shows about fitting and
structuring models on data like that is worth learning and recording, whether or not
the refit converges.

## Decision

Refit `unified_m3_mod` alone with more iterations, set in its own target:
`iter = 10000, warmup = 2000`, up from the shared `NITER` of 3500 with brms's default
warmup of 1750. That gives 8,000 post-warmup draws per chain, 4.6 times as many as now.
Leave the other nine fits, and the shared `NITER`, `NCHAINS`, `NTHREADS` and
`mod_control`, unchanged.

The outlier spread in m3 is not addressed by the refit. It is documented in the 2026.1
data notes, with #22's table as the evidence.

2026.1 is not published (#13) until Jared has reviewed the refit's diagnostics and
estimates.

## Consequences

- At m3's measured rate (5.94 hours for 3,500 iterations), 10,000 iterations take about
  17 hours on euler. Then `posterior_db`, `api_db` and `draws_parquet` rebuild, about
  45 minutes more. No other fit reruns.
- If bulk ESS grows in proportion to the draws, the lowest value reaches about 450.
  That may not hold. The worst-mixing parameters are the intercepts of flagged
  districts (Pittsburgh, Aldine, Pinellas), so the poor mixing may come from the model's
  structure rather than the run length.
- If m3 still misses the targets, it is not published. The miss and its diagnostics
  are recorded, and the next step is to consider restructuring the model rather than
  running it longer again. Those restructuring choices get their own decision record.
  Whether 2026.1 then ships without m3 or waits for a restructured model is decided
  there.
- m3's fit object grows from about 0.9 GB to about 2.5 GB. The published draws do not
  grow, because `posterior_db` samples 500 draws per model.
- The rebuild must use the launch settings (`CRDC_CORES=24 CRDC_NTHREADS=3`), or all ten
  fits read as outdated.

## Invariant

Give one model different sampling settings in its own `tar_target`; never change
`NITER`, `NCHAINS`, `NTHREADS` or `mod_control` to tune a single fit, because they
refit all ten models.
