# Run from the project root: Rscript tests/test_baseline_metrics.R
source("R/lib/baseline_metrics.R")
source("R/lib/gtfs_helpers.R")
equal <- function(actual, expected) stopifnot(isTRUE(all.equal(unname(actual), expected, tolerance = 1e-10)))
rejects <- function(expr) stopifnot(inherits(tryCatch(force(expr), error = identity), "error"))
equal(to_sec(c("23:59:00", "25:10:00", "", NA_character_)), c(86340, 90600, NA_real_, NA_real_))
rejects(to_sec("12:60:00"))
rejects(to_sec("-1:10:00"))
calendar <- data.frame(service_id = c("regular", "removed"), start_date = "20261101",
                       end_date = "20261130", tuesday = "1", sunday = "0")
exceptions <- data.frame(service_id = c("removed", "special", "regular"),
                         date = c("20261117", "20261117", "20261115"), exception_type = c("2", "1", "1"))
stopifnot(setequal(active_services(calendar, exceptions, as.Date("2026-11-17")), c("regular", "special")))
stopifnot(identical(active_services(NULL, exceptions, as.Date("2026-11-17")), "special"))
stopifnot(identical(active_services(calendar, exceptions, as.Date("2026-11-15")), "regular"))
stopifnot(!length(active_services(calendar, NULL, as.Date("2026-12-01"))))
nodes <- data.frame(stop_id = c("001", "002", "003", "004"), stop_name = LETTERS[1:4],
                    lat = rep(50, 4), lon = rep(-120, 4))
edges <- data.frame(from = c("001", "002"), to = c("002", "003"),
                    n_trips = c(10, 20), n_routes = c(1, 1),
                    trips_per_hour = c(1, 2), cost = c(2, 3))
x <- baseline_metrics(nodes, edges)
equal(x$summary$reachable_pair_share, 3 / 12)
equal(x$summary$mean_shortest_path_sec_reachable, 10 / 3)
equal(x$summary$mean_shortest_path_hops_reachable, 4 / 3)
equal(x$summary$global_efficiency_per_sec, (1 / 2 + 1 / 3 + 1 / 5) / 12)
equal(x$summary$n_weak_components, 2)
equal(x$summary$n_strong_components, 4)
equal(x$summary$largest_weak_component_share, 3 / 4)
equal(x$nodes$in_degree, c(0, 1, 1, 0))
equal(x$nodes$out_degree, c(1, 1, 0, 0))
equal(x$nodes$total_strength_trips_per_hour, c(1, 3, 2, 0))
equal(x$nodes$betweenness, c(0, 1, 0, 0))
equal(x$nodes$betweenness_normalized, c(0, 1 / 6, 0, 0))
equal(x$nodes$out_closeness_reachable_per_sec[1], 2 / 7)
equal(x$nodes$out_closeness_wf_per_sec[1], 4 / 21)
equal(x$nodes$out_harmonic_per_sec[1], (1 / 2 + 1 / 5) / 3)
stopifnot(all(is.na(x$nodes$out_closeness_reachable_per_sec[3:4])))
equal(x$nodes$out_harmonic_per_sec[3:4], c(0, 0))
equal(x$nodes$out_reachable_share, c(2 / 3, 1 / 3, 0, 0))
stopifnot(identical(x$nodes$stop_id, nodes$stop_id))

# Changing frequency should not change travel-time centrality.
triangle <- rbind(edges, transform(edges[1, ], from = "001", to = "003", cost = 20))
y <- baseline_metrics(nodes[1:3, ], triangle)
equal(y$nodes$betweenness, c(0, 1, 0))
frequent <- triangle
frequent$trips_per_hour <- c(1000, 0.1, 5000)
z <- baseline_metrics(nodes[1:3, ], frequent)
equal(z$nodes$betweenness, y$nodes$betweenness)
equal(z$nodes$out_harmonic_per_sec, y$nodes$out_harmonic_per_sec)
stopifnot(!isTRUE(all.equal(z$nodes$total_strength_trips_per_hour,
                           y$nodes$total_strength_trips_per_hour)))

# Equal-cost alternative paths split betweenness equally.
diamond <- data.frame(from = c("001", "001", "002", "003"),
                      to = c("002", "003", "004", "004"), n_trips = 1, n_routes = 1,
                      trips_per_hour = 1, cost = 1)
equal(baseline_metrics(nodes, diamond)$nodes$betweenness, c(0, 0.5, 0.5, 0))
equal(top_share(c(9, 1, 0), k = 1), 0.9)
stopifnot(is.na(top_share(rep(0, 4))))

# Handle an isolated stop.
single <- baseline_metrics(nodes[1, , drop = FALSE], edges[FALSE, ])
equal(single$summary$reachable_pair_share, 0)
equal(single$nodes$out_harmonic_per_sec, 0)
equal(single$nodes$betweenness_normalized, 0)
stopifnot(is.na(single$summary$mean_shortest_path_sec_reachable))

# Retention counts shared IDs, rather than comparing network sizes.
overlap <- baseline_overlap(nodes[1:3, ], edges, nodes[2:4, ],
                            transform(edges[2:1, ], from = c("002", "003"), to = c("003", "004")))
equal(overlap$weekday_nodes_retained_share, 2 / 3)
equal(overlap$weekday_edges_retained_share, 1 / 2)
equal(overlap$sunday_only_nodes, 1)
equal(overlap$sunday_only_edges, 1)
rejects(baseline_metrics(nodes, transform(edges, cost = c(0, 3))))
rejects(baseline_metrics(nodes, transform(edges, trips_per_hour = c(NA, 2))))
rejects(baseline_metrics(nodes, transform(edges, to = c("999", "003"))))
rejects(baseline_metrics(nodes, rbind(edges, edges[1, ])))
rejects(baseline_metrics(rbind(nodes, nodes[1, ]), edges))
cat("Baseline metric tests passed.\n")
