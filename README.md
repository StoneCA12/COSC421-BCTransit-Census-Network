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
    equity/            density-adjusted income/access and Sunday-loss analyses
    improvements/      equal-budget Sunday route scenarios and evaluation
    integration/       cross-workstream results
  reference/network/   immutable results from the completed network workstream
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

## Census and accessibility (Mridul)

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

This workflow uses checked-in merged networks, the Census handoff/GeoPackage,
and raw GTFS already in the repository. It needs no raw Census downloads and
does not rebuild or overwrite the earlier network/Census outputs. Missing
packages can be installed into `.R-library` using the installation approach
above. The three stages can also run separately:

```sh
Rscript R/09_income_accessibility.R
Rscript R/10_sunday_improvements.R
Rscript R/11_integrate_findings.R
```

RQ2 fits income/accessibility associations adjusted for population density;
RQ3 fits income/Sunday percentage-loss associations on DAs with positive
weekday access. Results include HC3 confidence intervals, primary-test Holm
adjustments, sample/exclusion records, rank associations and sensitivity fits.
The main definition uses exchange transfers, a fixed weekday reachability
base and the same system scope as the completed network work. Published Census
scores are reproduced and retained as a sensitivity check. See the immutable
[network references and provenance](data/reference/network/README.md).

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
