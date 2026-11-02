# Weekday and Sunday network baseline

Run `Rscript R/00_run_network_baseline.R` from the project root to rebuild the networks, metrics and figures.

Weekday: 2026-11-17 | Sunday: 2026-11-15

## Network summary

| City | Day | Stops | Edges | Trips | Routes | Mean degree | Density | Weak / strong components | Largest weak (%) | Largest strong (%) | Reachable pairs (%) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Kelowna | weekday | 854 | 1085 | 1353 | 30 | 2.541 | 0.00149 | 2 / 9 | 91.5 | 89.7 | 81.8 |
| Kelowna | sunday | 719 | 882 | 570 | 23 | 2.453 | 0.00171 | 5 / 19 | 66.1 | 60.1 | 40.5 |
| Kamloops | weekday | 533 | 681 | 871 | 26 | 2.555 | 0.00240 | 1 / 5 | 100.0 | 99.2 | 99.3 |
| Kamloops | sunday | 510 | 608 | 382 | 13 | 2.384 | 0.00234 | 1 / 1 | 100.0 | 100.0 | 100.0 |
| Vernon | weekday | 363 | 415 | 363 | 17 | 2.287 | 0.00316 | 2 / 2 | 73.8 | 73.8 | 61.2 |
| Vernon | sunday | 294 | 322 | 162 | 12 | 2.190 | 0.00374 | 2 / 2 | 78.6 | 78.6 | 66.2 |

## Paths and hubs

| City | Day | Mean path (hops) | Mean path (minutes) | Max finite path (minutes) | Top 5 strength (%) | Top 5 betweenness (%) |
|---|---|---:|---:|---:|---:|---:|
| Kelowna | weekday | 34.86 | 49.77 | 161.37 | 2.8 | 3.4 |
| Kelowna | sunday | 26.56 | 29.40 | 127.54 | 2.9 | 5.3 |
| Kamloops | weekday | 31.70 | 33.98 | 108.31 | 5.7 | 5.2 |
| Kamloops | sunday | 37.73 | 38.86 | 112.84 | 5.8 | 5.9 |
| Vernon | weekday | 23.53 | 34.63 | 154.61 | 7.7 | 7.7 |
| Vernon | sunday | 24.47 | 32.25 | 116.72 | 7.6 | 7.6 |

## Method and limitations

- Each directed edge connects consecutive stops on an active scheduled trip. Same-name stops within 40 m are merged across both days, including chains; self-loops are removed.
- Degree counts neighbours; total degree adds incoming and outgoing degree. Density is E/[N(N-1)]. Strength sums trips_per_hour, where frequency is trip count divided by the day's operating span. Summed edge frequency counts each trip segment, not unique trips.
- Betweenness and closeness use travel-time cost in seconds. Missing/non-positive clean edge averages receive 60 seconds; merged costs use trip-weighted means. The counts are in network_qc.csv. Waiting, transfer penalties, dwell times and timetable feasibility are excluded.
- Betweenness normalization uses (N-1)(N-2). Reachable-node closeness is r/sum(d), or NA if r=0. Corrected outward closeness multiplies this by r/(N-1). Harmonic centrality averages 1/d over all other stops; unreachable stops contribute zero. Closeness and harmonic values have units of inverse seconds.
- Weak components ignore direction; strong components require paths both ways. Reachability is the share of ordered distinct stop pairs with a directed path. Each day uses its own active stops, so a larger Sunday share does not establish improved accessibility.
- Path averages and maxima include reachable pairs only. Global efficiency averages 1/d over all ordered distinct pairs, with zero for unreachable pairs. Top-five concentration is the share of total strength or betweenness held by the five highest stops for that metric.
- Merging opposite-direction stops can allow transfers between them. Per-edge n_routes after merging is a lower bound, while scheduled trip/route totals come from the construction summary. Component labels are local to each graph.
- CSV shares are 0-1. pct_change is 100*(Sunday-weekday)/weekday, or NA for a zero weekday value. Overlap counts actual shared stop IDs and directed edges.

Full results are in data/processed/baseline/: network_metrics.csv, node_metrics.csv, component_sizes.csv, top_betweenness_stops.csv, weekday_sunday_comparison.csv, weekday_sunday_overlap.csv and network_qc.csv.

![Weekday and Sunday comparison](../figures/baseline/weekday_sunday_baseline.png)
