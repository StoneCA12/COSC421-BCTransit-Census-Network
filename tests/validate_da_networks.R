# Run after R/12_da_networks.R: Rscript tests/validate_da_networks.R
# Re-derives the DA networks from the stop networks in a different way and checks
# that the exported tables agree with each other.
suppressPackageStartupMessages(library(igraph))
source("R/lib/network_resilience.R")
cfg <- resilience_config
dir <- "data/processed/da_networks"
rd <- function(name) read.csv(file.path(dir, name), stringsAsFactors = FALSE,
                              colClasses = c(dauid = "character", from = "character", to = "character",
                                             da_a = "character", da_b = "character"))
nodes <- suppressWarnings(rd("da_nodes.csv"))
edges <- suppressWarnings(rd("da_edges.csv"))
border <- suppressWarnings(rd("da_border_links.csv"))
summ <- read.csv(file.path(dir, "da_network_summary.csv"), stringsAsFactors = FALSE)
stop_da <- read.csv("data/processed/census/stop_to_da.csv", stringsAsFactors = FALSE,
                    colClasses = c(final_node_id = "character", dauid = "character"))
close <- function(a, b) stopifnot(isTRUE(all.equal(a, b, tolerance = 1e-9)))

for (city in cfg$cities) {
  keep <- system_stop_ids(city)
  m <- stop_da[stop_da$city == city, ]
  for (day in cfg$days) {
    n <- nodes[nodes$city == city & nodes$day_type == day, ]
    e <- edges[edges$city == city & edges$day_type == day, ]
    s <- summ[summ$city == city & summ$day_type == day, ]
    net <- restrict_network(read_stop_network(city, day), keep)

    # 1. One row per DA; links only between known DAs, no self-links, no duplicates.
    stopifnot(!anyDuplicated(n$dauid), all(c(e$from, e$to) %in% n$dauid),
              !any(e$from == e$to), !anyDuplicated(e[c("from", "to")]))

    # 2. Every active stop is counted once, in its own DA.
    stopifnot(sum(n$n_stops) == nrow(net$nodes))
    counts <- table(m$dauid[match(net$nodes$stop_id, m$final_node_id)])
    close(as.numeric(n$n_stops[match(names(counts), n$dauid)]), as.numeric(counts))

    # 3. Service is conserved: trips_per_hour between + inside DAs = stop network total.
    close(sum(e$trips_per_hour) + sum(n$internal_trips_per_hour), sum(net$edges$trips_per_hour))

    # 4. Degree and strength match the edge table.
    close(as.numeric(n$out_degree), as.numeric(table(factor(e$from, levels = n$dauid))))
    close(n$in_strength, as.numeric(tapply(c(e$trips_per_hour, rep(0, nrow(n))),
                                           factor(c(e$to, n$dauid), levels = n$dauid), sum)))

    # 5. Reachability by breadth-first search on the exported edges.
    g <- graph_from_data_frame(e[c("from", "to")], directed = TRUE, vertices = n["dauid"])
    gs <- induced_subgraph(g, n$dauid[n$served])
    k <- vcount(gs)
    close(s$reachable_pair_share, round(sum(ego_size(gs, order = k, mode = "out") - 1) / (k * (k - 1)), 4))
    stopifnot(s$served_das == sum(n$served), s$da_links == nrow(e))

    # 6. Border pairs are unique and a "linked" flag means a link exists.
    b <- border[border$city == city, ]
    stopifnot(!anyDuplicated(b[c("da_a", "da_b")]), all(b$da_a != b$da_b))
    pair_in <- function(a, z) paste(a, z) %in% paste(e$from, e$to)
    close(b[[paste0(day, "_linked")]], pair_in(b$da_a, b$da_b) | pair_in(b$da_b, b$da_a))
  }
  # 7. Directed assortativity = Pearson correlation of the value at each link's
  #    start and end, over served DAs with a known value.
  assort <- read.csv(file.path(dir, "da_assortativity.csv"), stringsAsFactors = FALSE)
  for (day in cfg$days) {
    n <- nodes[nodes$city == city & nodes$day_type == day, ]
    e <- edges[edges$city == city & edges$day_type == day, ]
    for (a in c("median_household_income_2020", "population_density_km2")) {
      x <- setNames(n[[a]], n$dauid)
      ok <- n$dauid[n$served & !is.na(x)]
      k <- e[e$from %in% ok & e$to %in% ok, ]
      r <- cor(x[k$from], x[k$to])
      got <- assort[assort$city == city & assort$day_type == day & assort$attribute == a, ]
      close(got$assortativity, round(r, 4))
      stopifnot(got$p_value > 0, got$p_value <= 1, got$das_used == length(ok))
    }
  }

  # 8. Vernon is limited to its own system: no stop in Salmon Arm (north of 50.6 N).
  if (city == "vernon") {
    all_nodes <- read_stop_network(city, "weekday")$nodes
    stopifnot(all(all_nodes$lat[all_nodes$stop_id %in% keep] < 50.6))
  }
}
cat("DA network outputs validated.\n")
