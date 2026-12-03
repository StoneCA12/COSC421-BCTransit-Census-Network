# Run after R/00_run_resilience_analysis.R: Rscript tests/validate_resilience_outputs.R
# Re-derives exported results with independent methods: reachability by
# unweighted breadth-first search (the analysis uses weighted Dijkstra), exchange
# links from first principles, and table-to-table consistency.
suppressPackageStartupMessages(library(igraph))
source("R/lib/network_resilience.R")
cfg <- resilience_config
same <- function(actual, expected, tol = 1e-9) {
  stopifnot(isTRUE(all.equal(as.numeric(actual), as.numeric(expected), tolerance = tol)))
}
read_out <- function(path, ...) read.csv(path, stringsAsFactors = FALSE, ...)
# Ordered pairs of distinct stops joined by a directed path, by BFS from every stop.
reachable_pairs <- function(g) sum(ego_size(g, order = vcount(g), mode = "out") - 1)

single <- read_out("data/processed/vulnerability/single_stop_removal.csv", colClasses = c(stop_id = "character"))
curves <- read_out("data/processed/vulnerability/removal_curves.csv")
retention <- read_out("data/processed/sunday/sunday_retention.csv")
links_out <- read_out("data/processed/centrality/exchange_links.csv", colClasses = c(from = "character", to = "character"))
cent <- read_out("data/processed/centrality/stop_centrality.csv", colClasses = c(stop_id = "character"))
set.seed(1)
for (city in cfg$cities) {
  keep <- system_stop_ids(city)
  nets <- lapply(setNames(cfg$days, cfg$days), function(d) restrict_network(read_stop_network(city, d), keep))
  for (day in cfg$days) {
    net <- nets[[day]]
    # Exchange links: same exchange name, at least one bay, within 200 m.
    l <- links_out[links_out$city == city & links_out$day_type == day, ]
    if (nrow(l)) {
      stopifnot(all(exchange_name(l$from_name) == exchange_name(l$to_name)),
                all(is_bay_stop(l$from_name) | is_bay_stop(l$to_name)),
                all(l$distance_m <= cfg$exchange_max_m), all(l$from %in% net$nodes$stop_id))
    }
    for (variant in cfg$variants) {
      g <- stop_graph(net, variant)
      c_out <- cent[cent$city == city & cent$day_type == day & cent$variant == variant, ]
      same(sum(c_out$out_reachable), reachable_pairs(g))
      # Single-stop removal: the five most damaging stops and five random ones.
      s <- single[single$city == city & single$day_type == day & single$variant == variant, ]
      stopifnot(nrow(s) == vcount(g), all(s$disconnected_share >= 0 & s$disconnected_share <= 1),
                all(s$efficiency_loss >= -1e-12 & s$efficiency_loss <= 1))
      check <- unique(c(s$stop_id[order(-s$disconnected_share)][1:5], sample(s$stop_id, 5)))
      for (id in check) {
        others <- setdiff(V(g)$name, id)
        before <- distances(g, v = others, to = others, mode = "out", weights = NA)
        diag(before) <- Inf
        after <- reachable_pairs(delete_vertices(g, id))
        row <- s[s$stop_id == id, ]
        same(row$pairs_before, sum(is.finite(before)))
        same(row$pairs_before - row$pairs_disconnected, after)
      }
      # Attack curves start intact, stay within [0, 1] and order the random band.
      k <- curves[curves$city == city & curves$day_type == day & curves$variant == variant, ]
      stopifnot(all(k$connected_pair_retention[k$k == 0] == 1),
                all(k$connected_pair_retention >= 0 & k$connected_pair_retention <= 1))
      r <- k[k$strategy == "random", ]
      stopifnot(nrow(r) == length(cfg$removal_fractions),
                all(r$connected_pair_retention_p05 <= r$connected_pair_retention + 1e-12),
                all(r$connected_pair_retention <= r$connected_pair_retention_p95 + 1e-12))
    }
  }
  # Sunday retention of reachable pairs, by BFS on both days.
  for (variant in cfg$variants) {
    w <- stop_graph(nets$weekday, variant)
    s <- stop_graph(nets$sunday, variant)
    row <- retention[retention$city == city & retention$variant == variant, ]
    same(row$pair_retention, reachable_pairs(s) / reachable_pairs(w))
    same(row$stop_retention, vcount(s) / vcount(w))
    same(row$frequency_retention, sum(nets$sunday$edges$trips_per_hour) / sum(nets$weekday$edges$trips_per_hour))
  }
  cat(city, ": exchange links, reachability, single-stop removal, curves and Sunday retention verified.\n")
}
# Degree tables agree with the stop-level table, and ties at the cut-off are kept.
deg <- read_out("data/processed/centrality/degree_summary.csv")
top_deg <- read_out("data/processed/centrality/top_degree_stops.csv", colClasses = c(stop_id = "character"))
for (city in cfg$cities) for (day in cfg$days) {
  c_s <- cent[cent$city == city & cent$day_type == day & cent$variant == "service", ]
  c_e <- cent[cent$city == city & cent$day_type == day & cent$variant == "exchange", ]
  stopifnot(identical(c_s$total_degree, c_e$total_degree))
  row <- deg[deg$city == city & deg$day_type == day, ]
  same(row$mean_total_degree, mean(c_s$total_degree))
  same(row$mean_in_degree, sum(c_s$in_degree) / nrow(c_s))
  same(row$max_total_degree, max(c_s$total_degree))
  t <- top_deg[top_deg$city == city & top_deg$day_type == day, ]
  cutoff <- min(t$total_degree)
  stopifnot(setequal(t$stop_id, c_s$stop_id[c_s$total_degree >= cutoff]),
            sum(c_s$total_degree > cutoff) < 5, nrow(t) >= 5)
}
# Cross-city values are copied faithfully from their source tables.
x <- read_out("data/processed/cross_city/cross_city_indicators.csv")
cen <- read_out("data/processed/centrality/network_centralization.csv")
for (city in cfg$cities) {
  same(x$value[x$city == city & x$indicator == "Betweenness centralization (Freeman)"],
       cen$betweenness_centralization[cen$city == city & cen$day_type == "weekday" & cen$variant == "exchange"])
  same(x$value[x$city == city & x$indicator == "Stops kept"],
       retention$stop_retention[retention$city == city & retention$variant == "exchange"])
}
stopifnot(all(x$resilience_rank %in% 1:3 | is.na(x$value)))
cat("All resilience exports passed.\n")
