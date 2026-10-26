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
- **Statistics Canada 2021 Census**: dissemination-area population, density, median household income (`data/raw/census/`, to be added)

## Project structure
```
data/
  raw/                 original GTFS feeds (one folder per city)
  processed/
    clean/             networks built straight from GTFS + route shapes
    merged/            networks after merging duplicate stops (use these)
R/                     analysis scripts, run in numbered order
figures/               saved plots
report/                final write-up
```

## How to run
Open the project with the `.Rproj` file (so all paths start from the project folder), then:
```r
source("R/01_build_stop_networks.R")   # build weekday + Sunday networks from GTFS
source("R/01b_merge_stops.R")          # merge duplicate stops
source("R/02_plot_networks.R")         # draw the networks to figures/
```
Requires R with the `igraph` package.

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
