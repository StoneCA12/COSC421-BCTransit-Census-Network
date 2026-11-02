# Run after the baseline: Rscript tests/validate_baseline_outputs.R
suppressPackageStartupMessages(library(igraph))
same <- function(actual, expected) {
  stopifnot(isTRUE(all.equal(as.numeric(actual), as.numeric(expected), tolerance = 1e-9)))
}
out_dir <- "data/processed/baseline"
read_output <- function(name, ...) read.csv(file.path(out_dir, name), stringsAsFactors = FALSE, ...)
summary <- read_output("network_metrics.csv")
node_metrics <- read_output("node_metrics.csv", colClasses = c(stop_id = "character"))
component_sizes <- read_output("component_sizes.csv")
qc <- read_output("network_qc.csv")
stopifnot(nrow(summary) == 6, all(qc$validation_passed), !anyDuplicated(node_metrics[c("city", "day_type", "stop_id")]))
for (i in seq_len(nrow(summary))) {
  s <- summary[i, ]
  prefix <- paste0("data/processed/merged/", s$city, "_", s$day_type)
  nodes <- read.csv(paste0(prefix, "_nodes.csv"), colClasses = c(stop_id = "character"))
  edges <- read.csv(paste0(prefix, "_edges.csv"), colClasses = c(from = "character", to = "character"))
  g <- graph_from_data_frame(edges, directed = TRUE, vertices = nodes)
  x <- node_metrics[node_metrics$city == s$city & node_metrics$day_type == s$day_type, ]
  x <- x[match(V(g)$name, x$stop_id), ]
  stopifnot(nrow(x) == vcount(g), !anyNA(x$stop_id))
  same(s$n_nodes, vcount(g)); same(s$n_edges, ecount(g))
  same(s$mean_total_degree, mean(degree(g, mode = "all")))
  same(s$directed_density, edge_density(g, loops = FALSE))
  same(x$in_degree, degree(g, mode = "in")); same(x$out_degree, degree(g, mode = "out"))
  same(sum(x$in_strength_trips_per_hour), sum(edges$trips_per_hour))
  same(sum(x$out_strength_trips_per_hour), sum(edges$trips_per_hour))
  # Check reachability by traversing the graph.
  outward <- vapply(seq_len(vcount(g)), function(v) length(subcomponent(g, v, mode = "out")) - 1L, integer(1))
  same(x$out_reachable_nodes, outward)
  same(s$reachable_pair_share, sum(outward) / (vcount(g) * (vcount(g) - 1)))
  same(x$out_closeness_reachable_per_sec,
       closeness(g, mode = "out", weights = E(g)$cost, normalized = TRUE))
  same(x$in_closeness_reachable_per_sec,
       closeness(g, mode = "in", weights = E(g)$cost, normalized = TRUE))
  same(x$out_harmonic_per_sec,
       harmonic_centrality(g, mode = "out", weights = E(g)$cost, normalized = TRUE))
  same(x$in_harmonic_per_sec,
       harmonic_centrality(g, mode = "in", weights = E(g)$cost, normalized = TRUE))
  same(s$mean_shortest_path_sec_reachable, mean_distance(g, directed = TRUE, weights = E(g)$cost, unconnected = TRUE))
  same(s$mean_shortest_path_hops_reachable, mean_distance(g, directed = TRUE, weights = NA, unconnected = TRUE))
  same(s$max_shortest_path_sec_reachable, diameter(g, directed = TRUE, weights = E(g)$cost, unconnected = TRUE))
  for (mode in c("weak", "strong")) {
    c <- component_sizes[component_sizes$city == s$city & component_sizes$day_type == s$day_type &
                           component_sizes$mode == mode, ]
    same(sum(c$n_nodes), s$n_nodes)
    same(sum(c$node_share), 1)
  }
  cat(s$city, s$day_type, ": exported counts, paths, centralities and components verified.\n")
}
same(nrow(node_metrics), sum(summary$n_nodes))
cat("All six baseline exports passed.\n")
