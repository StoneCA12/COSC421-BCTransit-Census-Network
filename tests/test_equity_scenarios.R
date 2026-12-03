# Known-answer statistical and service-allocation checks; no downloads.
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
source("R/lib/sunday_scenarios.R")
equal <- function(actual, expected, tolerance = 1e-10) {
  stopifnot(isTRUE(all.equal(unname(actual), expected, tolerance = tolerance)))
}
rejects <- function(expr) stopifnot(inherits(tryCatch(force(expr), error = identity), "error"))

# Analytic HC3 fixture: intercept=1, slope=.6, leverages (.6,.3,.2,.3,.6),
# residuals (0,.4,-1.2,1.2,-.4). Covariance values calculated by hand.
d <- data.frame(x = 0:4, y = c(1, 2, 1, 4, 3))
fit <- hc3_fit(d, y ~ x)
equal(fit$coefficients$estimate, c(1, .6))
equal(unname(fit$covariance), matrix(c(.1822448979591837, -.0530612244897959,
  -.0530612244897959, .0726530612244898), 2, 2))
w <- c(1, 2, 4, 3, 2)
a <- hc3_fit(d, y ~ x, w); b <- hc3_fit(d, y ~ x, 100 * w)
equal(a$coefficients$estimate, b$coefficients$estimate)
equal(unname(a$covariance), unname(b$covariance))
stopifnot(!isTRUE(all.equal(a$coefficients$estimate, fit$coefficients$estimate)))
rejects(hc3_fit(d, y ~ x, c(0, 1, 1, 1, 1)))
rejects(hc3_fit(transform(d, duplicate = x), y ~ x + duplicate))
g <- income_groups(c(10, 10, 10, 20, 30, 40, NA))
stopifnot(all(g[1:3] == "lower"), is.na(g[7]))
equal(weighted_gini(c(0, 2), c(1, 1)), .5)
equal(weighted_gini(c(0, 2), c(3, 1)), .75)
equal(weighted_gini(rep(2, 3), c(1, 2, 5)), 0)
stopifnot(is.na(weighted_gini(c(0, 0), c(1, 1))))

# A<->B with C unserved: fixed denominator=2, frequency=1, reach=1
# per active stop, so accessibility at a common point is 1, not 2.
nodes <- data.frame(stop_id = c("001", "002", "003"), stop_name = c("A", "B", "C"),
  lat = 50, lon = -120, n_original_stops = 1)
edges <- data.frame(from = c("001", "002"), to = c("002", "001"), n_trips = 10,
  n_routes = 1, avg_travel_sec = 30, trips_per_hour = 1, cost = 30)
base <- list(nodes = nodes[1:2, ], edges = edges)
kernel <- matrix(1, 1, 3, dimnames = list(NULL, nodes$stop_id))
equal(equity_access(base, kernel, denominator = 2), 1)
uniform <- scenario_uniform(base, .1)
equal(equity_access(uniform, kernel, denominator = 2), 1.1)
equal(equity_service(uniform)$reachable, equity_service(base)$reachable)
equal(uniform$edges$cost, base$edges$cost)
# Complete B<->C templates restore C and all outward destinations.
route <- data.frame(from = c("002", "003"), to = c("003", "002"), n_trips = 10, n_routes = 1, cost = 45)
restored <- scenario_augment(base, route, 1, 10, nodes)
equal(equity_access(restored, kernel, denominator = 2), 4)
equal(as.numeric(equity_service(restored)$frequency), c(1, 2, 1))
stopifnot(nrow(restored$nodes) == 3, nrow(restored$edges) == 4)
equal(sum(restored$edges$n_trips) - sum(base$edges$n_trips), 20)
stopifnot(identical(scenario_augment(base, route, 0, 10, nodes), base))
reinforced <- scenario_augment(base, transform(route[1, ], from = "001", to = "002", cost = 1), 1, 10, nodes)
equal(reinforced$edges$cost[reinforced$edges$from == "001"], 30)
rejects(scenario_augment(base, route, -1, 10, nodes))
rejects(scenario_augment(base, route, 1, 10, nodes[1:2, ]))
# Walks connect paths but contribute no bus frequency.
bay_nodes <- transform(nodes, stop_name = c("Exchange Bay A", "Exchange Bay B", "Other"))
bay_net <- list(nodes = bay_nodes, edges = transform(edges[1, ], from = "001", to = "003"))
m <- equity_service(bay_net)
equal(m$frequency, c(1, 0, 1))
stopifnot(m$reachable[m$stop_id == "002"] == 2)
# Undefined zero-weekday percentages are excluded, negative losses retained,
# and recovered access is capped at the weekday deficit.
x <- data.frame(population = c(1, 3), weekday_exchange_fixed = c(0, 2), income_tercile = "lower")
s <- scenario_access_summary(x, c(0, 1), c(0, 3))
equal(s$mean_loss_pct_served, -50)
equal(s$population_weighted_capped_recovery, 3)
equal(s$deficit_recovered_share, 1)
cat("Equity and Sunday-scenario known-answer tests passed.\n")
