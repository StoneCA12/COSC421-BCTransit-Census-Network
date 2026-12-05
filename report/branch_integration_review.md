# Branch requirements audit and integration order

Inspected origin references on 2026-12-03 and refreshed them on 2026-12-05.
This is the integration/finalization branch, not a change to origin/main. Assignment
and proposal coverage below concern analysis/code; presentation and final-paper
submission are separate deliverables.

| Branch | Reviewed tip | Coverage and dependency |
|---|---|---|
| `origin/main` | `f0fdc34` | Census, baseline, Kaedyn's reviewed metrics and Bao's DA-network work are already merged. |
| `mridul-census-accessibility` | `c146b5b` | Original Census processing, node-to-DA mapping, legacy access and QC; already in origin/main. |
| `weekday_sunday_networks` | `204be35` | Network construction, baseline metrics and tests; already in origin/main. |
| `metrics-and-analysis` | `6f7ff5a` | Already in main: RQ1, network RQ3 and RQ4, degree interpretation, connectivity wording, explicit aggregation and session versions. |
| `bao/da-networks` | `211098c` | Already in main: confirmed transfer/scope rules, six DA graphs, border graphs, income/density assortativity and validation. |
| `density-adjusted-income/accessibility` | `60dd559` | RQ2, equity RQ3 and equal-budget RQ5; now integrates current main and reads live reviewed network outputs instead of deleted reference snapshots. Its complete runner and validators pass independently. |
| `mridul/finalize-accessibility` | this branch | Integrates those dependencies locally and supplies the single versioned primary handoff, consumer checks and independent score/geometry validation. |

## Recommended merge order

The first two stages of the original order (Kaedyn, then Bao) are complete.
The remaining order is:

1. `density-adjusted-income/accessibility` into main, using reviewed tip `60dd559`.
2. `mridul/finalize-accessibility` into main last. This branch incorporates that
   updated equity tip and resolves its overlap with the canonical handoff.

This order assumes the reviewed tips are retained. If a dependency changes or is
squash-merged, update/rebase this branch and rerun validation before merging.
Neither review nor finalization merges directly into main.

### Known conflicts and resolutions

- `R/lib/equity_analysis.R`: retain both `equity_network_inputs` (the live
  `data/processed/cross_city/` and `data/processed/sunday/` sources) and the
  canonical accessibility inputs plus `apply_final_accessibility_handoff()`.
  Do not restore the deleted `data/reference/network/` snapshots.
- `README.md`: retain one current Emmanuel section with the `07c` prerequisite,
  alongside the canonical, network and DA sections. Remove the older duplicate.
- The three equity/improvements/integration input manifests must be regenerated
  by their scripts after resolving code, not resolved by choosing old MD5 rows.
- Preserve Emmanuel's updated integration-report wording/provenance and the
  finalization branch's canonical-model explanation together.

All resolutions are confined to Mridul's branch. Publishing fixes to that branch
does not merge either pending PR into main or modify Emmanuel's branch.

## Requirements status in the integrated code

- Real GTFS and Census inputs, six directed weighted stop networks, source/quality
  checks and final-node consistency: implemented.
- Important-node identification, highest-degree ties, average-degree interpretation,
  centrality and structural stress tests: implemented in the metrics branch.
- Five agreed research questions: analysis implementations now exist for all five.
  Earlier missing equity/scenario/DA-graph items are supplied by the new branches.
- Neighbourhood DA graphs promised in the proposal: implemented by Bao, with
  separate service-frequency and zero-frequency transfer links and Census attributes.
- Primary accessibility definition: `exchange_fixed_v1`; fixed weekday denominator,
  confirmed Vernon scope, exchange transfers and 567 primary city/DA records.
- Statistical and scenario limitations remain material: city-specific ecological
  associations, HC3 without spatial-correlation correction; route gains optimized
  in-sample; fractional added trip equivalents, not executable timetables. These
  are documented assumptions, not evidence of a causal income effect or guaranteed
  practical route improvements.
- Bao's permutations test assortativity against shuffled values, not whether
  transit differs significantly from the geography/border graph. Avoid calling
  the transit-versus-geography difference statistically established without an
  appropriate additional test.
- Final paper/video, novelty/literature context, and exact download-date/source
  provenance completeness require the team's final submission check; this branch
  does not claim those non-code deliverables are complete.

## Validation commands after all merges

During this review, Bao's `12` stage and Emmanuel's complete `09`–`11` runner
were executed from isolated copies of their own branch tips. Their unit/output
validators passed. The combined local branch was then run through `07c` and the
equity/improvement runner, followed by the baseline, resilience, DA, final-handoff
and equity/scenario validators. Checks include raw-trip service budgets, model
samples, direct-path accessibility reconstruction and key-to-geometry alignment.
The original Census/merged/baseline work is retained.

```sh
Rscript R/07c_finalize_accessibility.R
Rscript tests/test_baseline_metrics.R
Rscript tests/validate_baseline_outputs.R
Rscript tests/test_network_resilience.R
Rscript tests/validate_resilience_outputs.R
Rscript tests/validate_da_networks.R
Rscript tests/test_final_accessibility.R
Rscript R/00_run_equity_improvements.R
Rscript tests/test_equity_scenarios.R
Rscript tests/validate_equity_outputs.R
Rscript tests/validate_final_accessibility.R
git diff --check
```

To regenerate all upstream analysis, follow the individual runners in README.
Raw Census downloads are needed only to rebuild original `03`, not to consume
the checked-in Census handoff or run the finalization, equity or DA stages.
