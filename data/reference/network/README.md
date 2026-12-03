# Network-workstream reference results

These two CSVs are unchanged snapshots from commit
`a71b7c23ae0d9f71ded8c4d9f812bb7b4da4b407` on
`origin/metrics-and-analysis`:

- `data/processed/cross_city/cross_city_indicators.csv`
- `data/processed/sunday/accessibility_retention.csv`

[Source commit and network report](https://github.com/StoneCA12/COSC421-BCTransit-Census-Network/blob/a71b7c23ae0d9f71ded8c4d9f812bb7b4da4b407/report/network_resilience.md).

`R/lib/network_resilience.R` is also reused verbatim from that commit. This
keeps exchange-transfer rules and system boundaries consistent with the
completed network work without requiring a branch merge to run RQ2/RQ3/RQ5.
The new equity pipeline reconstructs the original Census accessibility values
and independently reproduces the three `exchange_fixed` retention results.
The reference CSVs are inputs, never overwritten by the new pipeline.

Paths in the source report describe the source branch. Run instructions and
local outputs for this branch are documented in the repository README and
`report/integrated_findings.md`.
