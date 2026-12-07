# COSC421-BCTransit-Census-Network

Network analysis of the BC Transit systems in **Kelowna, Kamloops, and Vernon** (COSC 421, UBC Okanagan).
Each system is modelled as a directed, weighted stop network for a typical **weekday** and a **Sunday**, and combined with 2021 Census data on income and population density to study accessibility, resilience, and equity.

## Team
- **Bao Tran**: GTFS collection and cleaning, weekday/Sunday network construction
- **Mridul Nohria**: Census processing, stop-to-neighbourhood mapping, accessibility analysis
- **Kaedyn Hindley**: Centrality metrics, structural vulnerability, Sunday resilience, cross-city comparison
- **Emmanuel Okoye**: Income/density analysis, improvement scenarios, integration of findings

## Data
- **BC Transit GTFS** feeds for Kelowna, Kamloops, and Vernon (`data/raw/<city>/`)
- **Statistics Canada 2021 Census**: dissemination-area population, density, median household income (processed handoff in `data/processed/census/`; optional raw downloads in `data/raw/Census/`)

## Project structure
```
data/
  raw/                 original GTFS feeds (one folder per city)
  processed/
    clean/             networks built straight from GTFS + route shapes
    merged/            networks after merging duplicate stops (use these)
    baseline/          graph/stop metrics, weekday/Sunday changes and QC
    sunday/            Sunday resilience and accessibility retention
    cross_city/        network indicators and cross-city comparisons
    equity/            density-adjusted income/access and Sunday-loss analyses
    improvements/      equal-budget Sunday route scenarios and evaluation
    integration/       cross-workstream results
R/                     network, baseline and Census analysis scripts
figures/               saved plots
report/                generated baseline report and final write-up
```

## How to run

For the **Oct. 26-Nov. 4 network and baseline metrics milestone**, run from the
project root with R and `igraph` installed:

```sh
Rscript R/00_run_network_baseline.R
Rscript tests/test_baseline_metrics.R
Rscript tests/validate_baseline_outputs.R
```

The runner builds weekday/Sunday networks, merges stops, draws the maps and
calculates baseline metrics. Census data is not needed. To run the stages
individually in R:

```r
source("R/01_build_stop_networks.R")
source("R/01b_merge_stops.R")
source("R/02_plot_networks.R")
source("R/04_baseline_metrics.R")
```

Results are in `data/processed/baseline/`: network and stop metrics, component
sizes, top stops, weekday/Sunday changes, stop/edge retention and quality checks.
See [the baseline report](report/baseline_metrics.md) for results and definitions.
The comparison chart is `figures/baseline/weekday_sunday_baseline.png`.

Path metrics use travel-time cost; strength uses service frequency. Reachability
uses each day's active stops, so a higher Sunday share alone does not establish
improved accessibility. Existing Census analysis runs separately as described below.

## Final accessibility handoff (Mridul)

The primary dataset for the remaining analyses is
`data/processed/accessibility/da_accessibility.csv` (and the `da_accessibility`
layer in the GeoPackage alongside it). Model version **`exchange_fixed_v1`**
uses the confirmed system scope, exchange transfers and a fixed weekday
destination base. It contains 567 city/DA records: Kelowna 270, Kamloops 153 and
Vernon 144. The 33 out-of-scope Vernon/Shuswap DAs are retained separately for
audit, with `NA` primary scores. Missing Census values and zero-weekday
percentage denominators remain `NA`.

```sh
# After the existing 03, 05 and 07b outputs are available:
Rscript R/07c_finalize_accessibility.R
Rscript tests/test_final_accessibility.R
Rscript tests/validate_final_accessibility.R
```

The resilience and equity runners also run `07c` at the appropriate point.
Emmanuel's models and scenarios validate their graph reconstruction against the
handoff and consume its primary baseline scores. The cross-city summary uses
the same primary city statistics. Bao's DA-network keys must match this study
footprint exactly. Original `03` scores and all four `07b` variants remain
available as sensitivity results; they are not overwritten.

See [the exact formula, schema and sample rules](report/accessibility_handoff.md)
and [the branch audit and merge order](report/branch_integration_review.md).
From R, use `source("R/lib/final_accessibility.R")` followed by
`read_final_accessibility()` to load and validate the primary handoff.

## Original Census processing and accessibility sensitivity (Mridul)

Run `R/03_census_accessibility.R` from the repository root after the merged
networks are available. It consumes the existing networks without rebuilding
them, discovers the comprehensive 2021 BC Census Profile CSV by its schema, and
joins Census attributes to 2021 Dissemination Area (DA) boundaries. Download and
extract the Profile into `data/raw/Census/profile/` and the DA digital shapefile
(including `.dbf`, `.shx` and `.prj`) into `data/raw/Census/boundaries/`. The
geography-index CSV and metadata may remain alongside the Profile; they are not
used as profile observations. Census downloads and the optional local R library
are ignored by Git.

Dependencies are `sf`, `dplyr`, `tidyr`, `readr`, `igraph` and `ggplot2`.
Install missing packages once; the analysis never installs packages itself. For
a repository-local library, run this in R from the project root:

```r
dir.create(".R-library", showWarnings = FALSE)
.libPaths(c(".R-library", .libPaths()))
install.packages(c("sf", "dplyr", "tidyr", "readr", "igraph", "ggplot2"),
                 lib = ".R-library", repos = "https://cloud.r-project.org")
```

Then run:

```sh
Rscript R/03_census_accessibility.R
```

The final merged `stop_id` is exported as `final_node_id`. Study DAs intersect
1,200 m buffers around each transit system's combined weekday/Sunday nodes;
these are regional service footprints, including routes beyond city boundaries.
All distance calculations use EPSG:3005. For each DA's point-on-surface, access
is the sum of `F * R * exp(-distance / 400)` over system nodes within 800 m,
including nodes outside the DA. `F` is the maximum of incoming/outgoing
`trips_per_hour` strength; `R` is the outward reachable share of the other nodes
in that day's graph. Weekday and Sunday frequencies are comparable averages
over each representative day's operating span, with no five-day-total scaling.
Percent loss uses the raw weekday score as denominator and is `NA` when it is
zero. Fixed weekday-preferred merged-node coordinates keep day comparisons
spatially consistent; differences from day-specific points are recorded.

Main outputs in `data/processed/census/`:

- `da_attributes.csv`: the three requested Census variables for all BC DAs.
- `stop_to_da.csv`: unique final nodes, coordinates, DA assignments and fallback flags.
- `da_accessibility.csv`: team handoff with Census variables, weekday/Sunday
  access, loss, retention, nearby/active nodes and local frequency. Its primary
  key is **city + dauid**; overlapping transit systems can share DAs.
- `da_accessibility.gpkg`: the same records and complete DA geometries in EPSG:3005.
- `census_qc.csv`, `stop_mapping_qc.csv`, `accessibility_qc.csv`: principal QC
  summaries. Additional audit tables retain source flags, merge lineage checks,
  coordinate shifts, overlapping DAs, missing values, Sunday increases and zeros.
- `analysis_report.md`, `input_manifest.csv`, `session_info.txt`: run findings,
  exact input files and dependency versions.

Maps are saved to `figures/accessibility/weekday_accessibility.png` and
`figures/accessibility/sunday_accessibility_loss.png`. They use common colour
and spatial scales across cities; weekday square-root scaling is display-only.
Map frames are translated for faceting; exported spatial coordinates are unchanged.

Interpret these scores as a proximity/service/connectivity index. Whole rural
DAs can have representative points far from service, and the index does not
model walking barriers, transfer timing, destinations or population-weighted
residence locations. The comparison combines 2021 Census DAs/population,
2020 income and November 2026 transit schedules. Missing/suppressed Census
values remain `NA`; Sunday increases are retained for inspection. Reachability
uses each day's own network size, so a smaller Sunday graph can have a higher
reachable share.

## Network construction
- **Nodes** are bus stops. A **directed edge** links consecutive stops on a scheduled trip.
- **Days used:** Tuesday 2026-11-17 (weekday) and Sunday 2026-11-15, the same for every city.
- **Edge attributes:** `trips_per_hour` (service frequency) and `cost` (average travel time in seconds, used as distance for path-based metrics). Missing or non-positive travel times are set to 60 s.
- **Stop merging:** stops with the **same name within 40 m** are treated as one stop, e.g. both sides of a street. `merge_sensitivity.csv` compares results at 0–150 m.

## Network assumptions (confirmed by the network owner)

These rules apply to every analysis from 05 onward. The files in
`data/processed/merged/` are not changed; the rules are applied on top of them by
`R/lib/network_resilience.R`.

- **Exchange transfers.** The 40 m same-name merge keeps the bays of an exchange
  ("Queensway Exchange Bay A", "Bay B", ...) as separate nodes, so on their own
  they cannot be transferred between. Bays of one exchange are joined by
  **two-way walking links**: same exchange name, at least one stop is a lettered or
  numbered bay, within **200 m** (the widest exchange is 159 m). A walking link
  costs distance / **1.2 m/s** and carries no trips. Transfers are otherwise free:
  no waiting time or timed connections are modelled. This joins 10 exchanges in
  Kelowna and 4 in Kamloops (Vernon's Downtown Exchange is already one stop) and
  makes Kelowna one connected network on both days.
- **Vernon scope.** BC Transit's Vernon feed also carries the **Shuswap Regional
  (Salmon Arm)** routes. Their only link to Vernon, route 41 to Enderby, does not
  run on either study day, so they form a separate network and are **left out**.
  Vernon is the 268-stop weekday / 231-stop Sunday system, including its regional
  routes 60 (Enderby), 61 (Lumby) and 90 (UBCO). Route 90 ends at UBCO Exchange,
  which is also in Kelowna's study area; the two systems are analysed separately.
- **Days, frequency and Census year** are as above: Tue 2026-11-17 and Sun
  2026-11-15, `trips_per_hour` over each day's operating span, 2021 Census DAs.

The accessibility values published by `R/03_census_accessibility.R` predate these
rules (no exchange links, Vernon including Salmon Arm). The finalized primary
handoff is `data/processed/accessibility/da_accessibility.csv`, generated from
and independently checked against the `exchange_fixed` definition in `07b`.

## Using the networks
Load the files in `data/processed/merged/`:
- `<city>_<day>_edges.csv`: `from`, `to`, `n_trips`, `n_routes`, `avg_travel_sec`, `trips_per_hour`, `cost`
- `<city>_<day>_nodes.csv`: `stop_id`, `stop_name`, `lat`, `lon`, `n_original_stops`

```r
library(igraph)
edges <- read.csv("data/processed/merged/kelowna_weekday_edges.csv", colClasses = c(from = "character", to = "character"))
nodes <- read.csv("data/processed/merged/kelowna_weekday_nodes.csv", colClasses = c(stop_id = "character"))
g <- graph_from_data_frame(edges, directed = TRUE, vertices = nodes)
```

## Centrality, vulnerability and Sunday resilience (Kaedyn)

Stop centrality and degree, structural vulnerability (RQ1), the network side of
Sunday resilience (RQ3) and the cross-city comparison (RQ4). Results and
definitions are in [the resilience report](report/network_resilience.md).

**Prerequisites**

- R with `igraph`, plus `sf` for `R/07b_sunday_accessibility.R`. The published
  outputs used R 4.5.1, igraph 2.3.3 and sf 1.1.3. A repository-local
  `.R-library`, set up as in the Census section above, is used when present.
- The merged networks and baseline outputs, from `Rscript R/00_run_network_baseline.R`.
- The Census accessibility outputs, from `Rscript R/03_census_accessibility.R`
  (which needs the Census downloads described above). Only 03's outputs in
  `data/processed/census/` are read, not the raw Census files.

**Run** from the project root:

```sh
Rscript R/00_run_resilience_analysis.R    # runs 05, 06, 07, 07b, 07c, 08 and 08b; mostly 06
Rscript tests/test_network_resilience.R   # known-answer tests of R/lib/network_resilience.R
Rscript tests/validate_resilience_outputs.R
```

Outputs go to `data/processed/centrality/`, `vulnerability/`, `sunday/` and
`cross_city/`, and the figures to `figures/resilience/`. The runner also writes
the R, platform and package versions to
`data/processed/resilience_session_info.txt`. A rerun with the same versions on
the same platform reproduces the CSVs exactly. Other versions or platforms can
differ in the last few digits, which can reorder near-tied ranks and shift some
rank correlations slightly.

## Income, Sunday improvements and integrated findings (Emmanuel)

The [integrated report](report/integrated_findings.md) and its
[PDF copy](output/pdf/bc_transit_integrated_report.pdf) cover RQ2, the income
side of RQ3, and RQ5 alongside the network results. Run from the repository
root with `igraph`, `sf` and `ggplot2` installed:

```sh
Rscript R/00_run_equity_improvements.R
Rscript tests/test_equity_scenarios.R
Rscript tests/validate_equity_outputs.R
```

This workflow uses the checked-in merged networks, Census handoff and GeoPackage,
raw GTFS, and reviewed network results. The input tables come from
`data/processed/cross_city/` and `data/processed/sunday/`. Missing packages can
be installed into `.R-library` using the installation approach above. The
three stages can also run separately:

```sh
Rscript R/09_income_accessibility.R
Rscript R/10_sunday_improvements.R
Rscript R/11_integrate_findings.R
```

When running those stages individually, run `Rscript R/07c_finalize_accessibility.R`
first. The combined equity runner includes that handoff step automatically.

RQ2 fits income/accessibility associations adjusted for population density;
RQ3 fits income/Sunday percentage-loss associations on DAs with positive
weekday access. Results include HC3 confidence intervals, primary-test Holm
adjustments, sample/exclusion records, rank associations and sensitivity fits.
The main definition uses exchange transfers, a fixed weekday reachability
base and the same system scope as the completed network work. Published Census
scores are reproduced and retained as a sensitivity check. Definitions and
network provenance are in [the resilience report](report/network_resilience.md).

RQ5 selects **one Sunday route improvement per city**, comparing it with a
uniform increase of all existing Sunday trips. Each strategy adds exactly 10%
of that city's scheduled Sunday revenue bus-hours. The selected routes are
10-KEL (North Rutland / Downtown), 2-KAM (Parkcrest), and 5-VER (South Vernon).
The simulation exports route rankings, trip allocations, modified networks,
service-budget checks, DA/group outcomes and network/resilience comparisons.
Trip additions are fractional planning equivalents, not executable timetables.

Lower-income accessibility gains exceed the untargeted comparator, but the
selected frequency boosts add no coverage or structural redundancy and raise
the overall accessibility Gini. The report presents those tradeoffs alongside
the regression findings, including Vernon's greater adjusted Sunday percentage
loss at lower income. Outputs are in `data/processed/equity/`,
`data/processed/improvements/`, and `data/processed/integration/`; plots are in
`figures/equity/`. Input hashes and R/package versions accompany the results.

## DA-to-DA neighbourhood graphs (Bao)

Turns the stop networks into networks of neighbourhoods. Each node is a 2021
Census Dissemination Area (DA), with its population, density and median
household income. Two graphs are built:

- **Transit DA graph** (directed, one per city and day): DA A -> DA B when a bus
  goes from a stop in A straight to the next stop in B, weighted by the summed
  `trips_per_hour`. Exchange walking links count as links (0 trips per hour).
  Stop links inside one DA become that DA's `internal_trips_per_hour`.
- **Border DA graph** (undirected, one per city): DA A -- DA B when the two DA
  polygons share part of a border (a touching corner does not count). It is pure
  geography and is used to find neighbouring DAs that the bus does not link.

The graphs follow the network assumptions above. Stops are placed in DAs with
03's `stop_to_da.csv`, and a system's DAs are 03's study DAs within 1,200 m of
its stops, so Vernon has 144 DAs (the Salmon Arm DAs are left out). A DA is
"served" on a day if it contains at least one stop active that day; components
and reachability are measured among served DAs.

**Run** from the project root after 03 and 05 (needs `igraph`, `sf`, `ggplot2`;
only 03's outputs are read, not the raw Census files; runs in a few seconds):

```sh
Rscript R/12_da_networks.R
Rscript tests/validate_da_networks.R
```

Outputs in `data/processed/da_networks/`:

- `da_nodes.csv`: one row per city/day/DA with Census values, stop count,
  internal service, degree, strength (trips per hour), hop betweenness and reach.
- `da_edges.csv`: one row per city/day/directed DA link (`trips_per_hour`,
  `n_bus_links`, `n_walk_links`).
- `da_border_links.csv`: every pair of bordering DAs and whether a bus links them
  on each day.
- `da_network_summary.csv`, `da_border_summary.csv`: one row per city/day.
- `da_assortativity.csv`: assortativity by median household income and by
  population density, per city/day, with a permutation p-value (2,000 shuffles)
  and the same measure on the border graph for comparison.

Maps are in `figures/da_networks/<city>_da_network.png`.

| City | Day | DAs (served / system) | Population in served DAs | DA links | Bordering pairs linked by bus (both served) |
|---|---|---:|---:|---:|---:|
| Kelowna | Weekday | 212 / 270 | 83.8% | 466 | 58.5% |
| Kelowna | Sunday | 195 / 270 | 77.9% | 399 | 57.1% |
| Kamloops | Weekday | 125 / 153 | 85.5% | 272 | 52.3% |
| Kamloops | Sunday | 123 / 153 | 84.5% | 242 | 50.0% |
| Vernon | Weekday | 84 / 144 | 61.3% | 151 | 57.7% |
| Vernon | Sunday | 63 / 144 | 48.6% | 113 | 58.1% |

With exchange links, every served DA can reach every other served DA in all
three systems on both days. The main Sunday effect at DA level is coverage:
Vernon loses 21 served DAs, and the population living in a DA with a stop falls
from 61% to 49%. "Served" means a stop lies inside the DA, not that residents are
within walking distance; 03's accessibility index measures walking distance.

**Assortativity by income.** Assortativity asks whether DAs that are alike are
linked to each other: +1 means buses link rich DAs with rich and poor with poor,
0 means no pattern, -1 means buses mostly join unlike DAs. It is the correlation
between a value at the start and at the end of each DA link (served DAs with a
known value only). Because neighbouring DAs tend to have similar incomes, the
border graph gives the level expected from geography alone.

| City | Day | Income, transit graph | Income, border graph (geography) | Density, transit graph |
|---|---|---:|---:|---:|
| Kelowna | Weekday | 0.57 | 0.59 | 0.45 |
| Kelowna | Sunday | 0.55 | 0.58 | 0.41 |
| Kamloops | Weekday | 0.61 | 0.52 | 0.40 |
| Kamloops | Sunday | 0.61 | 0.51 | 0.44 |
| Vernon | Weekday | 0.42 | 0.45 | 0.48 |
| Vernon | Sunday | 0.50 | 0.47 | 0.42 |

All values are far from 0 (permutation p < 0.001): the bus mostly links
neighbourhoods of similar income. But they are close to the geography level, so
the network largely follows how income is already laid out across each city
rather than separating or mixing income groups by itself. Kamloops is the one
system clearly above geography (about +0.09). On Sunday the pattern barely
changes in Kelowna and Kamloops and rises in Vernon (0.42 to 0.50), where
Sunday links are slightly more income-sorted than geography (0.47).
