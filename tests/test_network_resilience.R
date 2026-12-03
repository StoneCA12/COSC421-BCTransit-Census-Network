# Run from the project root: Rscript tests/test_network_resilience.R
suppressPackageStartupMessages(library(igraph))
source("R/lib/network_resilience.R")
equal <- function(actual, expected) stopifnot(isTRUE(all.equal(unname(actual), expected, tolerance = 1e-10)))
rejects <- function(expr) stopifnot(inherits(tryCatch(force(expr), error = identity), "error"))

# Small helper: stops on a line of latitude 50, `east_m` metres apart from the first.
metre_lat <- 1 / (6371000 * pi / 180)
make_net <- function(ids, edges, names = paste("Stop", ids), north_m = 0, east_m = 0) {
  nodes <- data.frame(stop_id = ids, stop_name = names,
                      lat = 50 + north_m * metre_lat,
                      lon = -120 + east_m * metre_lat / cos(50 * pi / 180),
                      stringsAsFactors = FALSE)
  if (!"n_routes" %in% names(edges)) edges$n_routes <- 1
  if (!"trips_per_hour" %in% names(edges)) edges$trips_per_hour <- 1
  list(nodes = nodes, edges = edges)
}

# ---- exchange bays ----------------------------------------------------------
stopifnot(is_bay_stop(c("Orchard Park Exchange Bay D", "Rutland Exch Bay 12", "UBCO Exchange")) ==
            c(TRUE, TRUE, FALSE))
stopifnot(!is_bay_stop(c("Richter St at Bay Ave", "Boucherie Rd at Green Bay Rd", "Woodsdale Rd at Turtle Bay Crt")))
stopifnot(identical(exchange_name("  Orchard  Park Exchange Bay D "), "orchard park exchange"))
bays <- make_net(
  ids = c("001", "002", "003", "004", "005", "006"),
  edges = data.frame(from = "001", to = "002", cost = 30),
  names = c("X Exchange Bay A", "X Exchange Bay B", "X Exchange Bay C", "X Exchange",
            "Richter St at Bay Ave", "Richter St at Bay St"),
  north_m = c(0, 50, 300, 0, 1000, 1000), east_m = c(0, 0, 0, 100, 0, 20))
links <- exchange_links(bays$nodes)
pairs <- unique(t(apply(links[c("from", "to")], 1, sort)))
stopifnot(nrow(links) == 6, nrow(pairs) == 3,
          setequal(paste(pairs[, 1], pairs[, 2]), c("001 002", "001 004", "002 004")),
          all(links$exchange == "x exchange"))
equal(links$distance_m[links$from == "001" & links$to == "002"], 50)
equal(links$cost, links$distance_m / 1.2)
stopifnot(!nrow(exchange_links(bays$nodes, max_m = 10)))
# A walking link that duplicates a service edge is dropped; the reverse link stays.
g <- stop_graph(bays, "exchange", links)
stopifnot(ecount(g) == 6, sum(E(g)$type == "walk") == 5,
          all(E(g)$trips_per_hour[E(g)$type == "walk"] == 0))
stopifnot(ecount(stop_graph(bays, "service")) == 1)
rejects(stop_graph(make_net(c("001", "002"), data.frame(from = "001", to = "001", cost = 1)), "service"))
rejects(stop_graph(make_net(c("001", "002"), data.frame(from = "001", to = "002", cost = 0)), "service"))

# ---- centrality on a directed path plus an isolated stop ---------------------
path <- make_net(c("001", "002", "003", "004"),
                 data.frame(from = c("001", "002"), to = c("002", "003"), cost = c(2, 3),
                            trips_per_hour = c(1, 2)))
g <- stop_graph(path, "service")
x <- stop_centrality(g)
equal(x$in_degree, c(0, 1, 1, 0))
equal(x$out_degree, c(1, 1, 0, 0))
equal(x$total_strength, c(1, 3, 2, 0))
equal(x$betweenness, c(0, 1, 0, 0))
equal(x$betweenness_normalized, c(0, 1 / 6, 0, 0))
equal(x$out_harmonic[1], (1 / 2 + 1 / 5) / 3)
equal(x$in_harmonic[3], (1 / 3 + 1 / 5) / 3)
equal(x$out_closeness[1], 2 / 7)
stopifnot(all(is.na(x$out_closeness[3:4])))
equal(x$out_reachable, c(2, 1, 0, 0))
stopifnot(identical(x$articulation_point, c(FALSE, TRUE, FALSE, FALSE)))
equal(sum(x$pagerank), 1)
d <- degree_summary(x)
equal(c(d$n_bus_links, d$mean_in_degree, d$mean_total_degree, d$median_total_degree, d$max_total_degree),
      c(2, 0.5, 1, 1, 2))
equal(c(d$share_one_in_one_out, d$share_degree_4_plus, d$share_terminal), c(0.25, 0, 0.75))
# Top-k by degree keeps every stop tied at the cut-off and ranks ties as "min".
tied <- data.frame(stop_id = c("a", "b", "c", "d", "e"), total_degree = c(4, 6, 4, 4, 2),
                   total_strength = c(1, 1, 3, 2, 9))
td <- top_degree_stops(tied, k = 2)
stopifnot(identical(td$stop_id, c("b", "c", "d", "a")))
equal(td$degree_rank, c(1, 2, 2, 2))
stopifnot(nrow(top_degree_stops(tied, k = 1)) == 1, nrow(top_degree_stops(tied, k = 5)) == 5)
equal(gini(c(1, 1, 1, 1)), 0)
equal(gini(c(0, 0, 0, 4)), 0.75)
stopifnot(is.na(gini(c(0, 0))))
equal(share_of_top(c(6, 3, 1), 1), 0.6)

# A mutual star is maximally centralized.
star_edges <- data.frame(from = c("c", "c", "c", "c", "a", "b", "d", "e"),
                         to = c("a", "b", "d", "e", "c", "c", "c", "c"), cost = 1)
star <- stop_graph(make_net(c("c", "a", "b", "d", "e"), star_edges), "service")
star_cent <- stop_centrality(star)
equal(centralization_summary(star, star_cent)$betweenness_centralization, 1)
equal(centralization_summary(star, star_cent)$top5_betweenness_share, 1)
stopifnot(identical(adaptive_betweenness_order(star, 1), "c"))
# Static order breaks betweenness ties by frequency, then stop_id.
ties <- data.frame(stop_id = c("a", "b", "c"), betweenness = c(5, 5, 1), total_strength = c(1, 2, 3))
stopifnot(identical(static_order(ties, "betweenness"), c("b", "a", "c")))

# ---- removal damage ---------------------------------------------------------
d0 <- travel_times(g)
ref <- intact_reference(g, d0)
cut <- removal_damage(g, "002", ref)
equal(cut$stops_removed, 1)
equal(cut$pairs_before, 1)            # only 001 -> 003 among the survivors
equal(cut$pairs_disconnected, 1)
equal(cut$connected_pair_retention, 0)
equal(cut$efficiency_retention, 0)
equal(cut$largest_strong_share, 1 / 4)
leaf <- removal_damage(g, "004", ref)
equal(leaf$connected_pair_retention, 1)
equal(leaf$efficiency_retention, 1)
equal(leaf$reachable_share_all_pairs, 3 / 12)
# A detour keeps the pair connected but costs efficiency: 5 s becomes 20 s.
triangle <- make_net(c("001", "002", "003"),
                     data.frame(from = c("001", "002", "001"), to = c("002", "003", "003"),
                                cost = c(2, 3, 20)))
tg <- stop_graph(triangle, "service")
detour <- removal_damage(tg, "002")
equal(detour$connected_pair_retention, 1)
equal(detour$efficiency_retention, (1 / 20) / (1 / 5))
curve <- removal_curve(g, c("002", "004"), 0:2, ref)
equal(curve$k, 0:2)
equal(curve$connected_pair_retention, c(1, 0, 0))
# Random curves are reproducible from the seed.
a <- random_curves(g, 1:2, reps = 3, seed = 1, ref = ref)
b <- random_curves(g, 1:2, reps = 3, seed = 1, ref = ref)
stopifnot(identical(a, b), nrow(a) == 6)
# The row/column-sum shortcut equals direct summation over the surviving pairs.
set.seed(7)
rand <- sample_gnm(60, 150, directed = TRUE)
rand_edges <- as.data.frame(as_edgelist(rand))
names(rand_edges) <- c("from", "to")
rand_edges[] <- lapply(rand_edges, function(v) sprintf("%03d", v))
rand_edges$cost <- runif(nrow(rand_edges), 30, 300)
rg <- stop_graph(make_net(sprintf("%03d", 1:60), rand_edges), "service")
rd0 <- travel_times(rg)
rref <- intact_reference(rg, rd0)
for (gone in list("001", sprintf("%03d", c(5, 17, 33, 48)), sprintf("%03d", 1:30))) {
  keep <- !V(rg)$name %in% gone
  d1 <- travel_times(delete_vertices(rg, gone))
  x <- removal_damage(rg, gone, rref)
  equal(x$pairs_before, sum(is.finite(rd0[keep, keep])))
  equal(x$connected_pair_retention, sum(is.finite(d1)) / sum(is.finite(rd0[keep, keep])))
  equal(x$efficiency_retention, sum(1 / d1) / sum(1 / rd0[keep, keep]))
}
rejects(removal_damage(rg, "001", ref))   # a reference from another graph

# ---- redundancy -------------------------------------------------------------
cycle <- stop_graph(make_net(as.character(1:5), data.frame(from = as.character(1:5),
                                                          to = as.character(c(2:5, 1)), cost = 1)), "service")
r <- redundancy_summary(cycle)
equal(r$cyclomatic_number, 1)
equal(r$alpha_meshedness, 1 / 5)
equal(r$articulation_share, 0)
equal(r$bridge_share, 0)
equal(r$two_core_share, 1)
equal(r$largest_biconnected_share, 1)
equal(r$reciprocity, 0)
line <- stop_graph(make_net(as.character(1:4), data.frame(from = c("1", "2", "3", "2", "3", "4"),
                                                         to = c("2", "3", "4", "1", "2", "3"), cost = 1,
                                                         n_routes = c(1, 2, 1, 1, 2, 1))), "service")
r <- redundancy_summary(line)
equal(r$cyclomatic_number, 0)
equal(r$articulation_share, 2 / 4)
equal(r$bridge_share, 1)
equal(r$two_core_share, 0)
equal(r$largest_biconnected_share, 2 / 4)
equal(r$reciprocity, 1)
equal(r$multi_route_link_share, 2 / 6)
cat("Network resilience tests passed.\n")
