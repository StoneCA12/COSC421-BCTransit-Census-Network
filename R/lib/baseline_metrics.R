# Frequency measures strength; travel time measures distance.

baseline_graph <- function(nodes, edges) {
  stopifnot(all(c("stop_id", "stop_name", "lat", "lon") %in% names(nodes)),
            all(c("from", "to", "n_trips", "n_routes", "trips_per_hour", "cost") %in% names(edges)),
            nrow(nodes) > 0, !anyNA(nodes$stop_id), all(nzchar(nodes$stop_id)),
            !anyDuplicated(nodes$stop_id),
            all(is.finite(nodes$lat) & abs(nodes$lat) <= 90),
            all(is.finite(nodes$lon) & abs(nodes$lon) <= 180),
            all(edges$from %in% nodes$stop_id), all(edges$to %in% nodes$stop_id),
            !any(edges$from == edges$to), !anyDuplicated(edges[c("from", "to")]))
  for (column in c("n_trips", "n_routes", "trips_per_hour", "cost")) {
    stopifnot(all(is.finite(edges[[column]]) & edges[[column]] > 0))
  }
  stopifnot(all(edges$n_trips == floor(edges$n_trips)),
            all(edges$n_routes == floor(edges$n_routes)))
  igraph::graph_from_data_frame(edges, directed = TRUE, vertices = nodes)
}

top_share <- function(x, k = 5L) {
  if (sum(x) == 0) return(NA_real_)
  sum(head(sort(x, decreasing = TRUE), k)) / sum(x)
}

baseline_metrics <- function(nodes, edges) {
  g <- baseline_graph(nodes, edges)
  n <- igraph::vcount(g)
  m <- igraph::ecount(g)
  denominator <- n * (n - 1)
  weak <- igraph::components(g, mode = "weak")
  strong <- igraph::components(g, mode = "strong")
  cost_distance <- igraph::distances(g, mode = "out", weights = igraph::E(g)$cost)
  hop_distance <- igraph::distances(g, mode = "out", weights = NA)
  # Exclude self-pairs. Unreachable pairs contribute zero to 1 / distance.
  diag(cost_distance) <- Inf
  diag(hop_distance) <- Inf
  reachable <- is.finite(cost_distance)
  out_reachable <- rowSums(reachable)
  in_reachable <- colSums(reachable)
  finite_cost <- cost_distance[reachable]
  finite_hops <- hop_distance[reachable]
  # Closeness is undefined when no other stop is reachable.
  closeness <- function(d, counts) {
    d[!is.finite(d)] <- 0
    result <- counts / rowSums(d)
    result[counts == 0] <- NA_real_
    result
  }
  out_close <- closeness(cost_distance, out_reachable)
  in_close <- closeness(t(cost_distance), in_reachable)
  reach_denominator <- max(n - 1, 1)
  in_strength <- igraph::strength(g, mode = "in", weights = igraph::E(g)$trips_per_hour)
  out_strength <- igraph::strength(g, mode = "out", weights = igraph::E(g)$trips_per_hour)
  between <- igraph::betweenness(g, directed = TRUE, weights = igraph::E(g)$cost,
                                 normalized = FALSE)
  normalized_between <- if (n > 2) between / ((n - 1) * (n - 2)) else rep(0, n)
  node_metrics <- data.frame(
    nodes,
    in_degree = unname(igraph::degree(g, mode = "in")),
    out_degree = unname(igraph::degree(g, mode = "out")),
    total_degree = unname(igraph::degree(g, mode = "all")),
    in_strength_trips_per_hour = unname(in_strength),
    out_strength_trips_per_hour = unname(out_strength),
    total_strength_trips_per_hour = unname(in_strength + out_strength),
    betweenness = unname(between),
    betweenness_normalized = unname(normalized_between),
    out_closeness_reachable_per_sec = unname(out_close),
    in_closeness_reachable_per_sec = unname(in_close),
    out_closeness_wf_per_sec = ifelse(out_reachable > 0,
      out_close * out_reachable / reach_denominator, 0),
    out_harmonic_per_sec = rowSums(1 / cost_distance) / reach_denominator,
    in_harmonic_per_sec = colSums(1 / cost_distance) / reach_denominator,
    out_reachable_nodes = out_reachable,
    in_reachable_nodes = in_reachable,
    out_reachable_share = out_reachable / reach_denominator,
    in_reachable_share = in_reachable / reach_denominator,
    weak_component = unname(weak$membership),
    strong_component = unname(strong$membership),
    row.names = NULL, check.names = FALSE
  )
  component_table <- function(comp, mode) {
    data.frame(mode, component = seq_along(comp$csize), n_nodes = comp$csize,
               node_share = comp$csize / n, is_largest = comp$csize == max(comp$csize))
  }
  safe_mean <- function(x) if (length(x)) mean(x) else NA_real_
  safe_max <- function(x) if (length(x)) max(x) else NA_real_
  summary <- data.frame(
    n_nodes = n, n_edges = m,
    mean_in_degree = m / n, mean_out_degree = m / n, mean_total_degree = 2 * m / n,
    directed_density = if (denominator > 0) m / denominator else 0,
    n_weak_components = weak$no, largest_weak_component_nodes = max(weak$csize),
    largest_weak_component_share = max(weak$csize) / n,
    n_strong_components = strong$no, largest_strong_component_nodes = max(strong$csize),
    largest_strong_component_share = max(strong$csize) / n,
    reachable_ordered_pairs = sum(reachable), possible_ordered_pairs = denominator,
    reachable_pair_share = if (denominator > 0) sum(reachable) / denominator else 0,
    mean_shortest_path_hops_reachable = safe_mean(finite_hops),
    max_shortest_path_hops_reachable = safe_max(finite_hops),
    mean_shortest_path_sec_reachable = safe_mean(finite_cost),
    max_shortest_path_sec_reachable = safe_max(finite_cost),
    global_efficiency_hops = if (denominator > 0) sum(1 / hop_distance) / denominator else 0,
    global_efficiency_per_sec = if (denominator > 0) sum(1 / cost_distance) / denominator else 0,
    edge_trip_traversals = sum(edges$n_trips),
    total_edge_frequency_per_hour = sum(edges$trips_per_hour),
    mean_total_strength_trips_per_hour = mean(in_strength + out_strength),
    top5_strength_share = top_share(in_strength + out_strength),
    top5_betweenness_share = top_share(between)
  )
  list(summary = summary, nodes = node_metrics,
       components = rbind(component_table(weak, "weak"), component_table(strong, "strong")))
}

baseline_overlap <- function(weekday_nodes, weekday_edges, sunday_nodes, sunday_edges) {
  edge_key <- function(e) paste(e$from, e$to, sep = " -> ")
  wn <- weekday_nodes$stop_id; sn <- sunday_nodes$stop_id
  we <- edge_key(weekday_edges); se <- edge_key(sunday_edges)
  data.frame(
    shared_nodes = length(intersect(wn, sn)),
    weekday_only_nodes = length(setdiff(wn, sn)), sunday_only_nodes = length(setdiff(sn, wn)),
    weekday_nodes_retained_share = length(intersect(wn, sn)) / length(wn),
    shared_edges = length(intersect(we, se)),
    weekday_only_edges = length(setdiff(we, se)), sunday_only_edges = length(setdiff(se, we)),
    weekday_edges_retained_share = length(intersect(we, se)) / length(we)
  )
}
