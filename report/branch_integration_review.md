# Branch requirements audit and integration order

Inspected origin references on 2026-12-03; fetched before the review. This is a
local integration/finalization branch, not a change to origin/main. Assignment
and proposal coverage below concern analysis/code; presentation and final-paper
submission are separate deliverables.

| Branch | Reviewed tip | Coverage and dependency |
|---|---|---|
| `origin/main` | `1d67711` | Original Census work and six network/baseline outputs are already merged. |
| `mridul-census-accessibility` | `c146b5b` | Original Census processing, node-to-DA mapping, legacy access and QC; already in origin/main. |
| `weekday_sunday_networks` | `204be35` | Network construction, baseline metrics and tests; already in origin/main. |
| `metrics-and-analysis` | `6f7ff5a` | RQ1, network RQ3 and RQ4; addresses prior review with degree interpretation, connectivity wording, explicit aggregation and session versions. |
| `bao/da-networks` | `211098c` | Includes metrics branch; confirms transfer/scope rules, builds six directed DA graphs, border graphs, income/density assortativity and validation. |
| `density-adjusted-income/accessibility` | `792e835` | RQ2 and equity RQ3: density-adjusted city fits, HC3, sensitivities and inclusion logs. RQ5: one targeted route per city versus the same 10% revenue-hour untargeted budget; evaluated networks and integration. Based on origin/main with an older copied network helper. |
| `mridul/finalize-accessibility` | this branch | Integrates those dependencies locally and supplies the single versioned primary handoff, consumer checks and independent score/geometry validation. |

## Recommended merge order

1. `metrics-and-analysis` into main (includes the PR review fixes).
2. `bao/da-networks` into main (depends on the metrics/network rules).
3. `density-adjusted-income/accessibility` into main, resolving the two overlaps
   below without downgrading network helpers or removing documentation.
4. `mridul/finalize-accessibility` into main last. Its local history contains the
   reviewed dependency tips and the integration resolution, so after the earlier
   branches are merged the remaining substantive changes are the final handoff.

This order assumes the reviewed tips are retained. If a dependency changes or is
squash-merged, update/rebase this branch and rerun validation before merging.
The local main branch was behind origin/main and was not used as the base.

### Known conflicts and resolutions

- `R/lib/network_resilience.R`: add/add, because Emmanuel copied the older helper
  into a branch based on main. Retain Kaedyn's latest reviewed helper, including
  `degree_summary`, `top_degree_stops` and `write_session_info`. It is compatible
  with the equity and scenario functions; do not replace it with the older copy.
- `README.md`: retain both additions (Kaedyn/Bao methods and Emmanuel's equity
  instructions), plus the final handoff section. These are complementary sections.

The local integration merge resolves both. Nothing is pushed or merged into main
by this workflow. A future merge of the earlier PRs remains a team action.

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
