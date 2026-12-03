# 05_centrality_metrics.R
# Kaedyn: stop centrality and hub concentration for every city x day, in the
# service network and the exchange-linked network (see R/lib/network_resilience.R).
# Run from the project root after 04: Rscript R/05_centrality_metrics.R
#
# Stop level: in/out/total degree, frequency strength (trips_per_hour), travel-time
# betweenness, harmonic and standard closeness, frequency-weighted PageRank,
# reachability and articulation points (cut stops of the undirected footprint).
# Network level: Freeman degree/betweenness centralization, Gini concentration,
# top-stop shares and Spearman correlations between centrality measures.
# Each city is limited to its own system, which removes the separate Shuswap
# (Salmon Arm) network from Vernon's feed. Service-network values are checked
# against data/processed/baseline/node_metrics.csv; measures normalised by the
# stop count are rescaled from the full feed to the system for that check.
#
# Output (data/processed/centrality/):
#   stop_centrality.csv         one row per city/day/variant/stop
#   network_centralization.csv  one row per city/day/variant
#   centrality_correlations.csv Spearman correlation for each pair of measures
#   top_stops.csv               ten highest-betweenness stops per city/day/variant
#   degree_summary.csv          mean/median/max degree and degree shape per city/day
#   top_degree_stops.csv        top-5 stops by total degree per city/day, ties kept
#   exchange_links.csv          walking links added between exchange bays
#   system_scope.csv            stops and links kept from each GTFS feed
#   centrality_validation.csv   largest difference from the baseline metrics

if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
suppressPackageStartupMessages(library(igraph))
source("R/lib/network_resilience.R")
cfg <- resilience_config
out_dir <- "data/processed/centrality"
baseline <- read.csv("data/processed/baseline/node_metrics.csv", stringsAsFactors = FALSE,
                     colClasses = c(stop_id = "character"))
# Baseline column -> column of stop_centrality().
baseline_fields <- c(in_degree = "in_degree", out_degree = "out_degree", total_degree = "total_degree",
  in_strength_trips_per_hour = "in_strength", out_strength_trips_per_hour = "out_strength",
  total_strength_trips_per_hour = "total_strength", betweenness = "betweenness",
  betweenness_normalized = "betweenness_normalized", out_closeness_reachable_per_sec = "out_closeness",
  out_harmonic_per_sec = "out_harmonic", in_harmonic_per_sec = "in_harmonic",
  out_reachable_nodes = "out_reachable", in_reachable_nodes = "in_reachable")
measures <- c("total_degree", "total_strength", "betweenness", "out_harmonic", "in_harmonic", "pagerank")

stop_rows <- network_rows <- correlation_rows <- top_rows <- link_rows <- check_rows <- scope_rows <- list()
degree_rows <- top_degree_rows <- list()
for (city in cfg$cities) {
  keep <- system_stop_ids(city)
  for (day in cfg$days) {
    feed <- read_stop_network(city, day)
    net <- restrict_network(feed, keep)
    scope_rows[[paste(city, day)]] <- data.frame(city, day_type = day,
      feed_stops = nrow(feed$nodes), system_stops = nrow(net$nodes),
      feed_links = nrow(feed$edges), system_links = nrow(net$edges),
      excluded_stops = nrow(feed$nodes) - nrow(net$nodes),
      excluded_trips_per_hour = sum(feed$edges$trips_per_hour) - sum(net$edges$trips_per_hour))
    links <- exchange_links(net$nodes)
    one_way <- links[links$from < links$to, ]
    link_rows[[paste(city, day)]] <- data.frame(city = rep(city, nrow(one_way)),
      day_type = rep(day, nrow(one_way)), exchange = one_way$exchange,
      from = one_way$from, from_name = net$nodes$stop_name[match(one_way$from, net$nodes$stop_id)],
      to = one_way$to, to_name = net$nodes$stop_name[match(one_way$to, net$nodes$stop_id)],
      distance_m = one_way$distance_m, walk_sec = one_way$cost)

    for (variant in cfg$variants) {
      key <- paste(city, day, variant, sep = "/")
      g <- stop_graph(net, variant, links)
      cent <- stop_centrality(g)
      stopifnot(identical(cent$stop_id, net$nodes$stop_id))
      ranks <- data.frame(
        betweenness_rank = rank(-cent$betweenness, ties.method = "min"),
        strength_rank = rank(-cent$total_strength, ties.method = "min"),
        pagerank_rank = rank(-cent$pagerank, ties.method = "min"),
        harmonic_rank = rank(-cent$out_harmonic, ties.method = "min"),
        betweenness_percentile = rank(cent$betweenness, ties.method = "average") / nrow(cent))
      stop_rows[[key]] <- cbind(data.frame(city, day_type = day, variant),
                                net$nodes[c("stop_id", "stop_name", "lat", "lon", "n_original_stops")],
                                cent[-1], ranks)

      network_rows[[key]] <- cbind(data.frame(city, day_type = day, variant,
        n_links = ecount(g), walking_links = sum(E(g)$type == "walk")),
        centralization_summary(g, cent))

      pairs <- t(combn(measures, 2))
      correlation_rows[[key]] <- data.frame(city, day_type = day, variant,
        measure_x = pairs[, 1], measure_y = pairs[, 2],
        spearman = apply(pairs, 1, function(p) suppressWarnings(
          cor(cent[[p[1]]], cent[[p[2]]], method = "spearman"))))

      top <- head(order(-cent$betweenness, -cent$total_strength, cent$stop_id), 10)
      top_rows[[key]] <- cbind(rank = seq_along(top), stop_rows[[key]][top, ])

      if (variant == "service") {
        # Degree uses bus links only, so the service row stands for both variants.
        degree_rows[[key]] <- cbind(data.frame(city, day_type = day), degree_summary(cent))
        top_degree_rows[[key]] <- top_degree_stops(stop_rows[[key]][c("city", "day_type", "stop_id",
          "stop_name", "in_degree", "out_degree", "total_degree", "total_strength", "strength_rank",
          "betweenness_rank")])

        # The service network must reproduce the baseline stop metrics exactly.
        # The excluded Shuswap stops cannot be reached from Vernon, so only the
        # stop-count normalisation differs: rescale those baseline columns.
        nf <- nrow(feed$nodes)
        ns <- nrow(net$nodes)
        rescale <- c(betweenness_normalized = (nf - 1) * (nf - 2) / ((ns - 1) * (ns - 2)),
                     out_harmonic_per_sec = (nf - 1) / (ns - 1), in_harmonic_per_sec = (nf - 1) / (ns - 1))
        b <- baseline[baseline$city == city & baseline$day_type == day, ]
        stopifnot(nrow(b) == nf)
        b <- b[match(cent$stop_id, b$stop_id), ]
        stopifnot(nrow(b) == nrow(cent), !anyNA(b$stop_id))
        diffs <- vapply(names(baseline_fields), function(f) {
          x <- b[[f]] * (if (f %in% names(rescale)) rescale[[f]] else 1)
          y <- cent[[baseline_fields[[f]]]]
          stopifnot(identical(is.na(x), is.na(y)))
          if (all(is.na(x))) 0 else max(abs(x - y) / pmax(1, abs(x)), na.rm = TRUE)
        }, numeric(1))
        check_rows[[key]] <- data.frame(city, day_type = day, baseline_column = names(diffs),
                                        max_relative_difference = unname(diffs))
        if (any(diffs > 1e-9)) stop("Service centrality differs from the baseline: ", key)
      }
    }
  }
}

stop_tbl <- do.call(rbind, stop_rows)
network_tbl <- do.call(rbind, network_rows)
save_table(stop_tbl, out_dir, "stop_centrality.csv")
save_table(network_tbl, out_dir, "network_centralization.csv")
save_table(do.call(rbind, correlation_rows), out_dir, "centrality_correlations.csv")
save_table(do.call(rbind, top_rows), out_dir, "top_stops.csv")
save_table(do.call(rbind, degree_rows), out_dir, "degree_summary.csv")
save_table(do.call(rbind, top_degree_rows), out_dir, "top_degree_stops.csv")
save_table(do.call(rbind, link_rows), out_dir, "exchange_links.csv")
save_table(do.call(rbind, scope_rows), out_dir, "system_scope.csv")
save_table(do.call(rbind, check_rows), out_dir, "centrality_validation.csv")

cat("Centrality results saved to", out_dir, "\n")
print(network_tbl[c("city", "day_type", "variant", "n_stops", "walking_links",
                    "betweenness_centralization", "betweenness_gini", "top5_betweenness_share",
                    "articulation_share")], row.names = FALSE, digits = 3)
