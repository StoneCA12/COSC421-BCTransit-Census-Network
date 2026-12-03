# Helpers for the centrality, structural-vulnerability, Sunday-resilience and
# cross-city scripts (R/05-R/08). Base R + igraph only.
#
# Every city/day network is analysed in two versions:
#   service  - the merged stop network from 01/01b, unchanged.
#   exchange - the service network plus two-way walking links between the bays of
#              one named exchange, e.g. "Orchard Park Exchange Bay C" <-> "Bay D".
#              The 40 m same-name merge keeps bays apart, so routes that use
#              different bays of one exchange never meet in the service network.
# Frequency measures (degree, strength, PageRank) use service edges only. Path
# measures (reachability, betweenness, closeness, efficiency) use every edge, with
# cost = travel time in seconds; a walking link costs distance / 1.2 m/s.
# Each city is limited to its own transit system (system_stop_ids()).

resilience_config <- list(
  cities = c("kelowna", "kamloops", "vernon"),
  days = c("weekday", "sunday"),
  variants = c("service", "exchange"),
  exchange_max_m = 200,   # the widest exchange in these feeds is 159 m across
  walk_m_per_sec = 1.2,   # about 4.3 km/h
  removal_fractions = seq(0.01, 0.10, by = 0.01),
  random_reps = 100,      # random-failure curves per network
  null_reps = 500,        # random removals matched to each city's Sunday stop loss
  seed = 421
)

read_stop_network <- function(city, day, dir = "data/processed/merged") {
  prefix <- file.path(dir, paste0(city, "_", day))
  list(
    nodes = read.csv(paste0(prefix, "_nodes.csv"), stringsAsFactors = FALSE,
                     colClasses = c(stop_id = "character")),
    edges = read.csv(paste0(prefix, "_edges.csv"), stringsAsFactors = FALSE,
                     colClasses = c(from = "character", to = "character"))
  )
}

# A city's own transit system: the stops in the largest weakly connected component
# of its weekday exchange-linked network. That is every stop in Kelowna and
# Kamloops. Vernon's feed also carries the Shuswap Regional system (Salmon Arm);
# its only link to Vernon, route 41 to Enderby, runs on Wednesdays, so on the
# study days it is a separate network and is set aside.
system_stop_ids <- function(city, dir = "data/processed/merged") {
  g <- stop_graph(read_stop_network(city, "weekday", dir), "exchange")
  comp <- igraph::components(g, mode = "weak")
  igraph::V(g)$name[comp$membership == which.max(comp$csize)]
}

restrict_network <- function(net, keep) {
  from_in <- net$edges$from %in% keep
  to_in <- net$edges$to %in% keep
  if (any(from_in != to_in)) stop("A link crosses the transit-system boundary.")
  list(nodes = net$nodes[net$nodes$stop_id %in% keep, , drop = FALSE],
       edges = net$edges[from_in, , drop = FALSE])
}

haversine_m <- function(lat1, lon1, lat2, lon2) {
  r <- 6371000; rad <- pi / 180
  a <- sin((lat2 - lat1) * rad / 2)^2 +
    cos(lat1 * rad) * cos(lat2 * rad) * sin((lon2 - lon1) * rad / 2)^2
  2 * r * asin(pmin(1, sqrt(a)))
}

# Only a final "Bay <letter>" or "Bay <1-2 digits>" marks an exchange bay, so
# "Richter St at Bay Ave" and "Green Bay Rd" are not treated as bays.
bay_pattern <- "\\sbay\\s*([a-z]|[0-9]{1,2})$"
clean_stop_name <- function(x) gsub("\\s+", " ", tolower(trimws(x)))
is_bay_stop <- function(x) grepl(bay_pattern, clean_stop_name(x))
exchange_name <- function(x) sub(bay_pattern, "", clean_stop_name(x))

# Two-way walking links between stops that share an exchange name, where at least
# one stop of the pair is a bay and the two are within max_m metres.
exchange_links <- function(nodes, max_m = resilience_config$exchange_max_m,
                           walk_m_per_sec = resilience_config$walk_m_per_sec) {
  key <- exchange_name(nodes$stop_name)
  bay <- is_bay_stop(nodes$stop_name)
  links <- list()
  for (idx in split(seq_len(nrow(nodes)), key)) {
    if (length(idx) < 2 || !any(bay[idx])) next
    p <- t(utils::combn(idx, 2))
    p <- p[bay[p[, 1]] | bay[p[, 2]], , drop = FALSE]
    d <- haversine_m(nodes$lat[p[, 1]], nodes$lon[p[, 1]], nodes$lat[p[, 2]], nodes$lon[p[, 2]])
    p <- p[d <= max_m, , drop = FALSE]
    d <- d[d <= max_m]
    if (!nrow(p)) next
    links[[length(links) + 1]] <- data.frame(
      exchange = key[idx[1]], from = nodes$stop_id[c(p[, 1], p[, 2])],
      to = nodes$stop_id[c(p[, 2], p[, 1])], distance_m = c(d, d), stringsAsFactors = FALSE)
  }
  out <- if (length(links)) do.call(rbind, links) else
    data.frame(exchange = character(), from = character(), to = character(),
               distance_m = numeric(), stringsAsFactors = FALSE)
  out$cost <- pmax(out$distance_m / walk_m_per_sec, 1)
  out
}

# Directed stop graph for one variant. Edge attributes: cost (s), trips_per_hour,
# n_routes and type ("service" or "walk"). A walking link that duplicates a
# service edge is dropped, so the graph stays simple.
stop_graph <- function(net, variant = c("service", "exchange"), links = NULL) {
  variant <- match.arg(variant)
  nodes <- net$nodes
  edges <- net$edges
  stopifnot(nrow(nodes) > 0, !anyNA(nodes$stop_id), !anyDuplicated(nodes$stop_id),
            all(is.finite(nodes$lat) & is.finite(nodes$lon)),
            all(c(edges$from, edges$to) %in% nodes$stop_id),
            !any(edges$from == edges$to), !anyDuplicated(edges[c("from", "to")]),
            all(is.finite(edges$cost) & edges$cost > 0),
            all(is.finite(edges$trips_per_hour) & edges$trips_per_hour > 0))
  e <- data.frame(from = edges$from, to = edges$to, cost = edges$cost,
                  trips_per_hour = edges$trips_per_hour, n_routes = edges$n_routes,
                  type = "service", stringsAsFactors = FALSE)
  if (variant == "exchange") {
    if (is.null(links)) links <- exchange_links(nodes)
    links <- links[!paste(links$from, links$to) %in% paste(e$from, e$to), , drop = FALSE]
    if (nrow(links)) {
      e <- rbind(e, data.frame(from = links$from, to = links$to, cost = links$cost,
                               trips_per_hour = 0, n_routes = 0, type = "walk",
                               stringsAsFactors = FALSE))
    }
  }
  igraph::graph_from_data_frame(e, directed = TRUE, vertices = nodes)
}

service_subgraph <- function(g) {
  igraph::subgraph_from_edges(g, igraph::E(g)[igraph::E(g)$type == "service"],
                              delete.vertices = FALSE)
}

# Travel-time distances (s) between stops, rows = origins. Self-pairs are Inf so
# that sums over is.finite() and 1 / d count ordered pairs of distinct stops.
travel_times <- function(g) {
  d <- igraph::distances(g, mode = "out", weights = igraph::E(g)$cost)
  if (nrow(d)) diag(d) <- Inf
  d
}

gini <- function(x) {
  x <- sort(x[is.finite(x)])
  n <- length(x)
  if (n < 2 || sum(x) <= 0) return(NA_real_)
  sum((2 * seq_len(n) - n - 1) * x) / (n * sum(x))
}

share_of_top <- function(x, k) {
  if (sum(x) <= 0) return(NA_real_)
  sum(head(sort(x, decreasing = TRUE), k)) / sum(x)
}

# Stop-level centrality. Betweenness, closeness and reachability follow the
# variant's paths; degree, strength and PageRank describe scheduled service.
stop_centrality <- function(g) {
  n <- igraph::vcount(g)
  s <- service_subgraph(g)
  w <- igraph::E(s)$trips_per_hour
  d <- travel_times(g)
  reach <- is.finite(d)
  out_reach <- rowSums(reach)
  in_reach <- colSums(reach)
  finite_d <- d
  finite_d[!reach] <- 0
  between <- igraph::betweenness(g, directed = TRUE, weights = igraph::E(g)$cost,
                                 normalized = FALSE)
  undirected <- igraph::as_undirected(g, mode = "collapse", edge.attr.comb = "ignore")
  cut_points <- igraph::as_ids(igraph::articulation_points(undirected))
  in_strength <- igraph::strength(s, mode = "in", weights = w)
  out_strength <- igraph::strength(s, mode = "out", weights = w)
  data.frame(
    stop_id = igraph::V(g)$name,
    in_degree = unname(igraph::degree(s, mode = "in")),
    out_degree = unname(igraph::degree(s, mode = "out")),
    total_degree = unname(igraph::degree(s, mode = "all")),
    in_strength = unname(in_strength),
    out_strength = unname(out_strength),
    total_strength = unname(in_strength + out_strength),
    betweenness = unname(between),
    betweenness_normalized = if (n > 2) unname(between) / ((n - 1) * (n - 2)) else 0,
    out_harmonic = rowSums(1 / d) / max(n - 1, 1),
    in_harmonic = colSums(1 / d) / max(n - 1, 1),
    out_closeness = ifelse(out_reach > 0, out_reach / rowSums(finite_d), NA_real_),
    pagerank = unname(igraph::page_rank(s, directed = TRUE, weights = w)$vector),
    out_reachable = out_reach,
    in_reachable = in_reach,
    articulation_point = igraph::V(g)$name %in% cut_points,
    row.names = NULL, stringsAsFactors = FALSE
  )
}

# Hub concentration of a network, from stop_centrality() output.
centralization_summary <- function(g, cent) {
  n <- nrow(cent)
  b <- cent$betweenness
  data.frame(
    n_stops = n,
    degree_centralization = igraph::centr_degree(service_subgraph(g), mode = "all",
                                                 loops = FALSE)$centralization,
    betweenness_centralization = if (n > 2) sum(max(b) - b) / ((n - 1)^2 * (n - 2)) else NA_real_,
    betweenness_gini = gini(b),
    strength_gini = gini(cent$total_strength),
    top5_betweenness_share = share_of_top(b, 5),
    top1pct_betweenness_share = share_of_top(b, ceiling(0.01 * n)),
    top5_strength_share = share_of_top(cent$total_strength, 5),
    max_betweenness_normalized = max(cent$betweenness_normalized),
    zero_betweenness_share = mean(b == 0),
    articulation_points = sum(cent$articulation_point),
    articulation_share = mean(cent$articulation_point)
  )
}

# Degree profile of a network, from stop_centrality() output. Degree counts bus
# links only (in + out), so it is the same in both variants. A stop in the middle
# of a one-way line has in = out = 1 (total 2); a total of 4 or more marks a branch
# point or a stop where routes cross.
degree_summary <- function(cent) {
  deg <- cent$total_degree
  data.frame(
    n_stops = nrow(cent),
    n_bus_links = sum(cent$out_degree),
    mean_in_degree = mean(cent$in_degree),
    mean_out_degree = mean(cent$out_degree),
    mean_total_degree = mean(deg),
    median_total_degree = stats::median(deg),
    max_total_degree = max(deg),
    share_one_in_one_out = mean(cent$in_degree == 1 & cent$out_degree == 1),
    share_degree_4_plus = mean(deg >= 4),
    share_terminal = mean(cent$in_degree == 0 | cent$out_degree == 0)
  )
}

# Stops in the top k by total degree, keeping every stop tied at the cut-off
# (degree_rank = 1 + the number of stops with a strictly higher degree).
top_degree_stops <- function(stops, k = 5) {
  degree_rank <- rank(-stops$total_degree, ties.method = "min")
  keep <- which(degree_rank <= k)
  keep <- keep[order(degree_rank[keep], -stops$total_strength[keep], stops$stop_id[keep])]
  cbind(degree_rank = degree_rank[keep], stops[keep, , drop = FALSE], row.names = NULL)
}

# R, platform and package versions, so a rerun can be compared like for like.
write_session_info <- function(path, packages = c("igraph", "sf")) {
  versions <- vapply(packages, function(p) tryCatch(as.character(utils::packageVersion(p)),
                                                    error = function(e) "not installed"), character(1))
  for (p in packages) if (versions[[p]] != "not installed") loadNamespace(p)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeLines(c(paste(R.version.string, "|", paste(packages, versions, collapse = " | ")),
               "", utils::capture.output(utils::sessionInfo())), path)
}

# Redundancy of the undirected footprint (two-way walking links included in the
# exchange variant) and of the scheduled service (route overlap, two-way links).
redundancy_summary <- function(g) {
  u <- igraph::simplify(igraph::as_undirected(g, mode = "collapse", edge.attr.comb = "ignore"))
  n <- igraph::vcount(u)
  m <- igraph::ecount(u)
  cyclomatic <- m - n + igraph::components(u)$no
  blocks <- igraph::biconnected_components(u)
  largest_block <- if (blocks$no) max(vapply(blocks$components, length, integer(1))) else 1L
  s <- service_subgraph(g)
  routes <- igraph::E(s)$n_routes
  data.frame(
    undirected_links = m,
    cyclomatic_number = cyclomatic,
    cycles_per_100_stops = 100 * cyclomatic / n,
    alpha_meshedness = cyclomatic / (2 * n - 5),
    beta_index = m / n,
    gamma_index = m / (3 * (n - 2)),
    articulation_share = length(igraph::articulation_points(u)) / n,
    bridge_share = length(igraph::bridges(u)) / m,
    two_core_share = mean(igraph::coreness(u) >= 2),
    largest_biconnected_share = largest_block / n,
    reciprocity = igraph::reciprocity(s),
    multi_route_link_share = mean(routes >= 2),
    mean_routes_per_link = mean(routes)
  )
}

# Row, column and total sums of reachability and 1 / travel time in the intact
# graph, so each removal can be scored without copying the full distance matrix.
intact_reference <- function(g, d0 = travel_times(g)) {
  reach <- is.finite(d0)
  inverse <- 1 / d0
  list(ids = igraph::V(g)$name, reach = reach, inverse = inverse,
       reach_row = rowSums(reach), reach_col = colSums(reach), reach_total = sum(reach),
       inverse_row = rowSums(inverse), inverse_col = colSums(inverse), inverse_total = sum(inverse))
}

# Connectivity damage among the stops that remain after `removed` (stop IDs) are
# deleted, relative to the same surviving stops in the intact graph. Pairs that
# involve a removed stop are excluded, so this measures collateral damage:
#   connected_pair_retention - share of previously connected ordered pairs that
#                              still have a directed path;
#   efficiency_retention     - share of sum(1 / travel time) kept (detours count);
#   largest_*_share          - largest component relative to the ORIGINAL stop count.
removal_damage <- function(g, removed, ref = intact_reference(g)) {
  ids <- ref$ids
  stopifnot(identical(ids, igraph::V(g)$name))
  n <- length(ids)
  gone <- which(ids %in% removed)
  h <- igraph::delete_vertices(g, gone)
  d1 <- travel_times(h)
  # Sum over surviving pairs = total - removed rows - removed columns + removed block.
  r0 <- ref$reach_total - sum(ref$reach_row[gone]) - sum(ref$reach_col[gone]) +
    sum(ref$reach[gone, gone])
  e0 <- ref$inverse_total - sum(ref$inverse_row[gone]) - sum(ref$inverse_col[gone]) +
    sum(ref$inverse[gone, gone])
  r1 <- sum(is.finite(d1))
  e1 <- sum(1 / d1)
  strong <- igraph::components(h, mode = "strong")$csize
  weak <- igraph::components(h, mode = "weak")$csize
  data.frame(
    stops_removed = length(gone),
    pairs_before = r0,
    pairs_disconnected = r0 - r1,
    connected_pair_retention = if (r0 > 0) r1 / r0 else NA_real_,
    efficiency_retention = if (e0 > 0) min(1, e1 / e0) else NA_real_,
    largest_strong_share = if (length(strong)) max(strong) / n else 0,
    largest_weak_share = if (length(weak)) max(weak) / n else 0,
    reachable_share_all_pairs = if (n > 1) r1 / (n * (n - 1)) else 0
  )
}

removal_curve <- function(g, order, ks, ref = intact_reference(g)) {
  do.call(rbind, lapply(ks, function(k) cbind(k = k, removal_damage(g, head(order, k), ref))))
}

# Greedy attack: repeatedly remove the stop with the highest travel-time
# betweenness in the damaged graph (ties -> higher frequency, then stop_id).
adaptive_betweenness_order <- function(g, k) {
  removed <- character(0)
  h <- g
  for (step in seq_len(min(k, igraph::vcount(g)))) {
    b <- igraph::betweenness(h, directed = TRUE, weights = igraph::E(h)$cost)
    s <- igraph::strength(h, mode = "all", weights = igraph::E(h)$trips_per_hour)
    pick <- igraph::V(h)$name[order(-b, -s, igraph::V(h)$name)[1]]
    removed <- c(removed, pick)
    h <- igraph::delete_vertices(h, pick)
  }
  removed
}

# Static attack order from intact-network centrality (ties -> frequency, stop_id).
static_order <- function(cent, field) {
  cent$stop_id[order(-cent[[field]], -cent$total_strength, cent$stop_id)]
}

# Random removal orders. Pass the same seed for both variants of a city/day so the
# service and exchange-linked networks lose the same stops (common random numbers).
random_curves <- function(g, ks, reps, seed, ref = intact_reference(g)) {
  set.seed(seed)
  ids <- igraph::V(g)$name
  do.call(rbind, lapply(seq_len(reps), function(r) {
    cbind(rep = r, removal_curve(g, sample(ids, max(ks)), ks, ref))
  }))
}

title_city <- function(x) paste0(toupper(substr(x, 1, 1)), substring(x, 2))

save_table <- function(x, dir, name) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  write.csv(x, file.path(dir, name), row.names = FALSE, na = "NA")
}
