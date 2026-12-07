# Final accessibility definition and DA handoff

Mridul Nohria. Model version: **exchange_fixed_v1**.

This finalizes the proximity/frequency/connectivity measure in proposal Section V.
The proposal specified the three components rather than a particular equation.
Bao's confirmed network rules, Kaedyn's `exchange_fixed` sensitivity and Emmanuel's
primary models already agree on this definition. The shared handoff makes that
agreement executable and versioned.

## Primary formula

For city system c, DA i and representative day t:

```text
A_i,t = sum over system nodes s within 800 m:
        F_s,t * [outward reachable OTHER nodes_s,t / (N_c,weekday - 1)]
        * exp(-d_i,s / 400)
```

- `F` is max(incoming bus strength, outgoing bus strength), weighted by
  `trips_per_hour`. Walking links contribute no service frequency.
- `N_c,weekday` is fixed on both days and in the improvement scenarios. Sunday
  destinations that lose service do not shrink the denominator.
- `d` is straight-line distance from the DA's point-on-surface to each final
  merged node, in EPSG:3005. Nodes outside the DA contribute within 800 m.
- Canonical node coordinates prefer the weekday merged-node point, as in `03`.
- Weekday is Tuesday 2026-11-17; Sunday is 2026-11-15. Frequency is averaged over
  each representative day's operating span, not a five-day weekday total.
- No separate score normalization by city or day is applied.

`accessibility_loss = weekday - Sunday`; percentage loss is `100*(weekday-Sunday)/weekday`;
retention is `Sunday/weekday`. Both ratios are NA for zero weekday access.

## Scope and transfers

The system is the largest weak component of the weekday exchange-linked graph.
This keeps all Kelowna and Kamloops nodes and excludes Shuswap from Vernon.
The retained Vernon system includes regional routes 60, 61 and 90; it is not
restricted to municipal boundaries. The same final merged stop IDs are used
throughout, never raw IDs substituted to force a join.

Named bays of the same exchange are connected in both directions within 200 m,
at walking speed 1.2 m/s. These represent baseline transfer opportunities,
not extra bus service or a free improvement-scenario intervention. Other walking
barriers, waiting times and timetable feasibility are not modeled.

The fixed city DA footprint uses complete DAs intersecting 1,200 m buffers around
its system nodes. Rural DAs with zero access remain in the primary dataset.
Overlapping city systems can share a DA: the primary key is **city + dauid**.
City-specific equity fits avoid pooling these duplicates as independent records.

| City | Primary DAs | Weekday / Sunday nodes | Fixed denominator | Missing income | Weekday / Sunday zero-access DAs |
|---|---:|---:|---:|---:|---:|
| Kelowna | 270 | 854 / 719 | 853 | 15 | 54 / 71 |
| Kamloops | 153 | 533 / 510 | 532 | 6 | 19 / 19 |
| Vernon | 144 | 268 / 231 | 267 | 2 | 56 / 71 |

All primary records have observed population and density. Missing/suppressed
income remains NA. The excluded 33 Vernon/Shuswap records remain auditable,
with `in_system = FALSE`, an exclusion reason, and NA primary scores. Their
original sensitivity scores are retained; exclusions are not fabricated zeros.

## Outputs and consumption

`R/07c_finalize_accessibility.R` writes `data/processed/accessibility/`:

- `da_accessibility.csv`: 567 primary records, version, Census attributes,
  canonical weekday/Sunday scores, losses, retention and descriptive variables.
- `da_accessibility.gpkg`: primary `da_accessibility` layer and `excluded_das` layer,
  complete geometries in EPSG:3005, with the same keyed attributes.
- `da_accessibility_all_das.csv` and `excluded_das.csv`: all 600 legacy city/DA keys
  and the 33 explicit exclusions. Out-of-scope primary fields are NA.
- `model_definition.csv`: parameters, dates, system counts and denominators.
- `city_summary.csv`: sample/QC counts and two explicitly named aggregate measures.
- `node_service_metrics.csv`, `accessibility_validation.csv`, `input_manifest.csv`
  and `session_info.txt`: final-node scoring, independent checks and provenance.

The city retention headline is `sum(P * A_Sunday) / sum(P * A_weekday)`, the ratio
of population-weighted accessibility totals: approximately 44.7%, 52.9% and
58.9% for Kelowna, Kamloops and Vernon. This differs from the population-weighted
mean of DA retention ratios (40.0%, 52.3%, 48.8%). Both are exported. The fraction
losing all Sunday access conditions on residents of DAs with positive weekday
access; it is not a fraction of all residents in the footprint.

Emmanuel's `equity_prepare()` independently reconstructs scores, fails on
definition/footprint/Census discrepancies, then takes primary baseline values
from this handoff. Original `03` scores remain the published sensitivity.
The scenario kernel retains this fixed geographic and destination base. Bao's
DA-graph node keys must match the primary handoff. Cross-city primary statistics
are read from the shared city summary; the original published sensitivity remains.

## Reproduce and validate

Existing `03`, `05` and `07b` outputs are prerequisites. Raw Census files are
not needed for this finalization stage. With `igraph` and `sf` installed:

```sh
Rscript R/07c_finalize_accessibility.R
Rscript tests/test_final_accessibility.R
Rscript R/00_run_equity_improvements.R
Rscript tests/validate_final_accessibility.R
Rscript tests/test_equity_scenarios.R
Rscript tests/validate_equity_outputs.R
```

The producer validates scores against `07b`, recomputes membership and checks
the DA-network footprint. The independent validator uses an all-pairs path
matrix, direct edge sums and distances to reconstruct scores, and verifies
key-to-geometry alignment against `03`. Numerical comparisons use tolerances;
byte identity across R/package/platform versions is not promised.

To rebuild upstream methods from the real GTFS, run the baseline and resilience
runners first; regenerate `03` only when rebuilding the Census source processing.
All four `07b` variants and the original `03` outputs remain untouched by `07c`.
