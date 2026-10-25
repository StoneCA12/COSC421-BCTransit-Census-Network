# COSC421-BCTransit-Census-Network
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
