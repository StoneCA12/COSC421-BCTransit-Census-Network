# Census and transit accessibility run

Completed (UTC): 2026-10-27 19:18:04 UTC
Profile selected by schema: data/raw/Census/profile/98-401-X2021006_English_CSV_data_BritishColumbia.csv
DA shapefile: data/raw/Census/boundaries/lda_000a21a_e.shp

Final merged stop_id is exported as final_node_id. All six edge sets passed clean-to-merged lineage checks.
Frequencies are trips_per_hour: one representative date's trip count divided by that system/day's full operating span.
No weekday-total rescaling or separate accessibility normalization was applied.

Profile: 22,705,530 source rows; 7848 BC DAs; 7848 matched BC polygons; 0 missing polygon joins.
Final table: 600 city/DA records, 585 distinct DAs. All city/DA keys are unique.
BC-wide missing values: population 28, density 28, income 719 (study counts below).
Independent all-node path-matrix and all-DA distance-matrix checks passed; see the two *_validation.csv files.

## City results

| City | DAs | Nodes mapped | Missing population | Missing density | Missing income | Weekday zero access | Sunday zero access | Sunday > weekday |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Kelowna | 270 | 854/854 (100.00%) | 0 | 0 | 15 | 54 | 71 | 0 |
| Kamloops | 153 | 533/533 (100.00%) | 0 | 0 | 6 | 19 | 19 | 0 |
| Vernon | 177 | 363/363 (100.00%) | 0 | 0 | 5 | 67 | 87 | 7 |

## Assumptions and limitations

- Study areas are regional transit-system footprints: DAs intersect 1,200 m buffers around union-of-days merged nodes.
- Whole intersecting DAs are retained, including rural polygons with representative points far from service; zero access is a valid result.
- The primary key is city + dauid. Overlapping systems may include the same DA; do not pool them as independent neighbourhoods without adjustment.
- A fixed final-node point uses weekday coordinates when available, otherwise Sunday; day-specific shifts are recorded in node_coordinate_qc.csv.
- 7 day-specific node points differ from the fixed point (maximum shift 18.85 m).
- Mapping uses within, then boundary intersection, then nearest only up to 25 m. Every exception is exported.
- Reachability uses each day's corresponding graph vertex count. Sunday can gain reachable share if its smaller graph is better connected.
- Frequency is an average over operating hours, not total daily departures, peak frequency or unique vehicle counts at an interchange.
- Directional reachability is topological: no transfer schedules, waiting time, walking barriers, travel time or destinations are modeled.
- DA point-on-surface locations are not population-weighted residence locations; straight-line distance is a proxy for walking access.
- Income is measured in 2020, Census geography/population in 2021 and transit schedules in November 2026; this is not a longitudinal causal comparison.
- Suppression/missing Census values remain NA; percentages/ratios are NA when weekday access is zero.
- Sunday increases are retained and listed in sunday_increase_das.csv. No formal equity regressions are fitted here.
- Map frames are translated for faceting, using a common spatial scale and common colour scales; only the display of weekday scores uses sqrt.

## Reproduce

```sh
Rscript R/03_census_accessibility.R
```

See input_manifest.csv for exact Bao inputs and source sizes, the three main QC files for counts, and session_info.txt for package versions.
Elapsed seconds: 63.6
