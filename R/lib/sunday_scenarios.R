# Whole-route, fractional-trip Sunday counterfactuals. Expected trip copies are
# a planning relaxation, not a feasible timetable. Revenue duration includes
# dwell between the first departure and last arrival; deadhead/layover is absent.
source("R/lib/equity_analysis.R")

scenario_gtfs <- function(city, keep) {
  folder <- file.path("data/raw", title_city(city))
  read_feed <- function(name) {
    path <- file.path(folder, paste0(name, ".txt"))
    if (!file.exists(path)) return(NULL)
    read.csv(path, colClasses = "character", stringsAsFactors = FALSE,
      check.names = FALSE, fileEncoding = "UTF-8-BOM")
  }
  trips <- read_feed("trips"); times <- read_feed("stop_times")
  routes <- read_feed("routes"); calendar <- read_feed("calendar"); exceptions <- read_feed("calendar_dates")
  map <- equity_read(file.path("data/processed/merged", paste0(city, "_stop_merge_map.csv")), c("stop_id", "new_id"))
  equity_assert(!anyDuplicated(trips$trip_id) && !anyDuplicated(map$stop_id), "Duplicate GTFS/merge keys.")
  dates <- c(weekday = "2026-11-17", sunday = "2026-11-15")
  days <- list()
  for (day in names(dates)) {
    active <- active_services(calendar, exceptions, as.Date(dates[[day]]))
    trip <- trips[trips$service_id %in% active, ]
    st <- times[times$trip_id %in% trip$trip_id, ]
    seq <- as.numeric(st$stop_sequence)
    equity_assert(all(is.finite(seq)) && !anyDuplicated(data.frame(st$trip_id, seq)), "Invalid GTFS sequence.")
    st <- st[order(st$trip_id, seq), ]
    st$arr <- to_sec(st$arrival_time); st$dep <- to_sec(st$departure_time)
    st$arr[is.na(st$arr)] <- st$dep[is.na(st$arr)]
    st$dep[is.na(st$dep)] <- st$arr[is.na(st$dep)]
    st$mapped <- map$new_id[match(st$stop_id, map$stop_id)]
    equity_assert(!anyNA(st$mapped), "Active GTFS stop absent from the final merge map.")
    groups <- split(seq_len(nrow(st)), st$trip_id)
    own <- vapply(groups, function(k) {
      present <- st$mapped[k] %in% keep
      equity_assert(all(present) || !any(present), "GTFS trip crosses the city-system boundary.")
      all(present)
    }, logical(1))
    own_ids <- names(groups)[own]
    trip <- trip[trip$trip_id %in% own_ids, ]
    groups <- groups[own]
    trip$duration_hours <- vapply(trip$trip_id, function(id) {
      k <- groups[[id]]
      equity_assert(length(k) >= 2, "Active trip has fewer than two stops.")
      (st$arr[tail(k, 1)] - st$dep[k[1]]) / 3600
    }, numeric(1))
    equity_assert(all(is.finite(trip$duration_hours) & trip$duration_hours > 0), "Missing/nonpositive revenue-trip duration.")
    trip$route_name <- routes$route_long_name[match(trip$route_id, routes$route_id)]
    st <- st[st$trip_id %in% own_ids, ]
    n <- nrow(st)
    k <- which(st$trip_id[-n] == st$trip_id[-1])
    segments <- data.frame(trip_id = st$trip_id[k], from = st$mapped[k], to = st$mapped[k + 1],
      raw_from = st$stop_id[k], raw_to = st$stop_id[k + 1], travel = st$arr[k + 1] - st$dep[k])
    segments$route_id <- trip$route_id[match(segments$trip_id, trip$trip_id)]
    segments <- segments[segments$from != segments$to, ]
    segments$cost <- segments$travel
    segments$cost[!is.finite(segments$cost) | segments$cost <= 0] <- 60
    equity_assert(all(trip$trip_id %in% segments$trip_id), "A revenue trip has no non-loop service edges.")
    days[[day]] <- list(trips = trip, segments = segments)
  }
  days
}

scenario_route_edges <- function(segments) {
  idx <- split(seq_len(nrow(segments)), paste(segments$from, segments$to))
  do.call(rbind, lapply(idx, function(k) data.frame(from = segments$from[k[1]], to = segments$to[k[1]],
    n_trips = length(k), cost = mean(segments$cost[k]), n_routes = length(unique(segments$route_id[k])))))
}

# Add every segment of a route's observed trip templates at the same multiplier.
# The Sunday averaging span is fixed; no independent free edge additions occur.
scenario_augment <- function(base, additions, multiplier, span_hours, weekday_nodes) {
  equity_assert(is.finite(multiplier) && multiplier >= 0 && is.finite(span_hours) && span_hours > 0,
    "Invalid scenario multiplier/span.")
  if (multiplier == 0) return(base)
  b <- base$edges
  a <- additions
  a$n_trips <- a$n_trips * multiplier
  e <- merge(b, a, by = c("from", "to"), all = TRUE, suffixes = c("_base", "_add"), sort = TRUE)
  nb <- ifelse(is.na(e$n_trips_base), 0, e$n_trips_base)
  na <- ifelse(is.na(e$n_trips_add), 0, e$n_trips_add)
  cb <- ifelse(is.na(e$cost_base), 0, e$cost_base)
  ca <- ifelse(is.na(e$cost_add), 0, e$cost_add)
  nr_b <- ifelse(is.na(e$n_routes_base), 0, e$n_routes_base)
  nr_a <- ifelse(is.na(e$n_routes_add), 0, e$n_routes_add)
  # n_routes remains a lower bound as in the upstream merged files.
  # Extra departures do not change existing links' running times. Only newly
  # restored edges receive template travel times; this isolates service changes
  # from differences in the mix of observed trip running times.
  cost <- ifelse(nb > 0, cb, ca)
  average <- ifelse(nb > 0, e$avg_travel_sec, ca)
  edges <- data.frame(from = e$from, to = e$to, n_trips = nb + na,
    n_routes = pmax(nr_b, nr_a), avg_travel_sec = average,
    trips_per_hour = (nb + na) / span_hours, cost = cost)
  new <- setdiff(unique(c(edges$from, edges$to)), base$nodes$stop_id)
  equity_assert(all(new %in% weekday_nodes$stop_id), "Restored route introduces an unknown weekday stop.")
  list(nodes = rbind(base$nodes, weekday_nodes[match(new, weekday_nodes$stop_id), , drop = FALSE]), edges = edges)
}
scenario_uniform <- function(base, fraction) {
  equity_assert(is.finite(fraction) && fraction >= 0, "Invalid untargeted increase.")
  net <- base
  net$edges$n_trips <- net$edges$n_trips * (1 + fraction)
  net$edges$trips_per_hour <- net$edges$trips_per_hour * (1 + fraction)
  net
}

scenario_access_summary <- function(data, before, after, income_group = "all") {
  which_group <- if (income_group == "all") rep(TRUE, nrow(data)) else
    if (income_group == "unknown") is.na(data$income_tercile) else data$income_tercile %in% income_group
  x <- data[which_group, ]; a <- before[which_group]; b <- after[which_group]
  pop <- x$population; wk <- x$weekday_exchange_fixed
  served <- wk > 0
  deficit <- pmax(wk - a, 0)
  recovery <- pmin(pmax(b - a, 0), deficit)
  data.frame(income_group, das = nrow(x), population = sum(pop),
    mean_access_before = weighted.mean(a, pop), mean_access_after = weighted.mean(b, pop),
    mean_access_gain = weighted.mean(b - a, pop),
    relative_access_gain_pct = if (sum(pop * a) > 0) 100 * sum(pop * (b - a)) / sum(pop * a) else NA_real_,
    retention_ratio = sum(pop * b) / sum(pop * wk),
    mean_loss_pct_served = weighted.mean(100 * (1 - b[served] / wk[served]), pop[served]),
    deficit_recovered_share = if (sum(pop * deficit) > 0) sum(pop * recovery) / sum(pop * deficit) else NA_real_,
    population_weighted_capped_recovery = sum(pop * recovery),
    zero_access_das = sum(b == 0), population_without_access = sum(pop[b == 0]),
    newly_served_das = sum(a == 0 & b > 0), newly_served_population = sum(pop[a == 0 & b > 0]),
    population_losing_access = sum(pop[b < a - 1e-9]),
    weighted_gini = weighted_gini(b, pop))
}
scenario_objective <- function(data, before, after) {
  x <- scenario_access_summary(data, before, after, "lower")
  x$population_weighted_capped_recovery
}

scenario_network_summary <- function(net, weekday, baseline_hub_id) {
  g <- stop_graph(net, "exchange")
  d <- travel_times(g)
  n <- igraph::vcount(g); nw <- nrow(weekday$nodes)
  b <- igraph::betweenness(g, directed = TRUE, weights = igraph::E(g)$cost)
  ref <- intact_reference(g, d)
  damage <- removal_damage(g, baseline_hub_id, ref)
  data.frame(active_stops = n, service_edges = nrow(net$edges),
    walking_links = sum(igraph::E(g)$type == "walk"),
    strong_components = igraph::components(g, mode = "strong")$no,
    reachable_pair_share_active_stops = sum(is.finite(d)) / (n * (n - 1)),
    reachable_pair_share_weekday_base = sum(is.finite(d)) / (nw * (nw - 1)),
    global_efficiency_per_second_weekday_base = sum(1 / d) / (nw * (nw - 1)),
    betweenness_centralization = sum(max(b) - b) / ((n - 1)^2 * (n - 2)),
    max_betweenness_normalized = max(b) / ((n - 1) * (n - 2)),
    baseline_hub_id, baseline_hub_pair_loss = 1 - damage$connected_pair_retention,
    baseline_hub_efficiency_loss = 1 - damage$efficiency_retention)
}
