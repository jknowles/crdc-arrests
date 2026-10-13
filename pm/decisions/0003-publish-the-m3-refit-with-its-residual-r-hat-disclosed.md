# 3. Publish the m3 refit with its residual R-hat disclosed

**Date:** 2026-10-13
**Status:** accepted

## Context

Decision 0002 refit `unified_m3_mod` with 10,000 iterations and 2,000 warmup. It set
the bar at R-hat below 1.01 and bulk ESS above 400, and said a fit that missed would not
be published.

The refit (#31) took 17h 37m. Every parameter cleared ESS 400: the lowest bulk ESS is
719 and the lowest tail ESS is 1,127. 17,358 of 17,363 parameters have R-hat below
1.01. The other five are district intercepts with R-hat between 1.0102 and 1.0117:
three in Illinois (1712000, 1709930, 1734510) and two in Virginia (5103130, 5103240).
Their bulk ESS runs from 936 to 1,209. Before the refit, 495 parameters were above 1.01
and the largest R-hat was 1.042. There are still no divergent transitions and no
maximum-tree-depth hits, and the minimum BFMI is 0.75.

## Decision

Publish the m3 refit in 2026.1. The five intercepts above 1.01 are close enough to the
bar to accept, on the condition that the release discloses them.

The 2026.1 documentation states:
- m3's convergence diagnostics, with the five districts named;
- the 2026.1 diagnostics for the other nine fits;
- the outlier spread decision 0002 left in place: m3 gives each district one intercept
  across all four waves, so a misreported year moves every wave's estimate (DeKalb CUSD
  428: 310 estimated against 2 reported in 2023-24).

## Consequences

- #13 can proceed once the disclosure is in its documentation list.
- R-hat 1.01 stays the bar for later releases. Accepting values slightly above it needs
  its own recorded judgment, with the parameters named and the disclosure stated.
- The restructuring 0002 would have triggered (a district-by-year term, or treating
  outlier years separately) is not taken up now. It remains the response if a later
  fit misses by more, or if the outlier spread turns out to matter more than the
  disclosure covers.
