# Read-back checks: independent path-matrix scoring and raw-trip-to-edge lineage.
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
source("R/lib/sunday_scenarios.R")
close <- function(a, b, tolerance = 1e-8) stopifnot(length(a) == length(b),
  all(is.na(a) == is.na(b)), all(abs(a - b) < tolerance | (is.na(a) & is.na(b))))
prepared <- equity_prepare()
da <- equity_read("data/processed/equity/da_analysis.csv", "dauid")
coefs <- equity_read("data/processed/equity/regression_coefficients.csv")
samples <- equity_read("data/processed/equity/model_samples.csv")
members <- equity_read("data/processed/equity/sample_membership.csv", "dauid")
budgets <- equity_read("data/processed/improvements/service_budgets.csv")
alloc <- equity_read("data/processed/improvements/trip_allocations.csv", "trip_id")
candidates <- equity_read("data/processed/improvements/route_candidate_evaluation.csv")
outcomes <- equity_read("data/processed/improvements/da_scenario_accessibility.csv", "dauid")
summary <- equity_read("data/processed/improvements/scenario_summary.csv")
network <- equity_read("data/processed/improvements/network_comparison.csv", "baseline_hub_id")
stopifnot(!anyDuplicated(da[c("city", "dauid")]), nrow(da) == 600,
  !anyDuplicated(outcomes[c("city", "strategy", "variant", "dauid")]),
  nrow(budgets) == 9, sum(budgets$strategy == "targeted") == 3, sum(candidates$selected) == 3)
for (dir in c("data/processed/equity", "data/processed/improvements", "data/processed/integration")) {
  manifest <- equity_read(file.path(dir, "input_manifest.csv"))
  stopifnot(all(file.exists(manifest$path)), identical(unname(tools::md5sum(manifest$path)), manifest$md5))
}
for (i in seq_len(nrow(samples))) {
  s <- samples[i, ]; m <- members[members$city == s$city & members$variant == s$variant & members$rq == s$rq, ]
  stopifnot(nrow(m) == s$footprint_das, sum(m$included) == s$included,
    s$included + s$missing_census_or_invalid_income + s$undefined_loss_after_census_exclusion == s$footprint_das)
  if (s$rq == "RQ3") stopifnot(!any(m$included & m$undefined_loss))
}
for (rq in c("RQ2", "RQ3")) {
  idx <- coefs$variant == "exchange_fixed" & coefs$rq == rq & coefs$specification == "density_adjusted" & coefs$term == "income_10k"
  close(coefs$p_holm_primary_family[idx], p.adjust(coefs$p_value[idx], "holm"))
}
for (city in equity_config$cities) {
  ctx <- prepared$contexts[[city]]; x <- ctx$data
  for (rq in c("RQ2", "RQ3")) {
    y <- x; y$income <- y$median_household_income_2020 / 10000; y$density <- log1p(y$population_density_km2)
    y$outcome <- if (rq == "RQ2") log1p(y$weekday_exchange_fixed) else
      ifelse(y$weekday_exchange_fixed > 0, 100 * (1 - y$sunday_exchange_fixed / y$weekday_exchange_fixed), NA_real_)
    y <- y[is.finite(y$income) & y$income > 0 & is.finite(y$density) & is.finite(y$outcome), ]
    fit <- lm(outcome ~ income + density, y)
    result <- coefs[coefs$city == city & coefs$variant == "exchange_fixed" & coefs$rq == rq &
      coefs$specification == "density_adjusted" & coefs$term == "income_10k", ]
    close(unname(coef(fit)["income"]), result$estimate)
  }
  ranked <- candidates[candidates$city == city, ]; selected <- ranked[ranked$selected, ]
  stopifnot(nrow(selected) == 1, selected$eligible, selected$rank == 1,
    selected$objective_lower_income_capped_recovery >= max(ranked$objective_lower_income_capped_recovery[ranked$eligible]) - 1e-8)
  original <- ctx$sunday$edges
  for (strategy in c("baseline", "untargeted", "targeted")) {
    budget <- budgets[budgets$city == city & budgets$strategy == strategy, ]
    a <- alloc[alloc$city == city & alloc$strategy == strategy, ]
    close(sum(a$added_revenue_hours), budget$actual_added_revenue_hours)
    close(sum(a$expected_extra_copies), budget$expected_added_trips)
    close(a$added_revenue_hours, a$template_duration_hours * a$expected_extra_copies)
    close(budget$actual_added_revenue_hours, budget$allowed_added_revenue_hours)
    if (strategy != "baseline") close(budget$actual_added_revenue_hours, .1 * budget$baseline_revenue_hours)
    if (strategy == "targeted") stopifnot(length(unique(a$route_id)) == 1,
      all(a$route_id == budget$selected_route_id), all(a$template_day == budget$template_day))
    path <- file.path("data/processed/improvements/networks", paste0(city, "_", strategy))
    nodes <- equity_read(paste0(path, "_nodes.csv"), "stop_id")
    edges <- equity_read(paste0(path, "_edges.csv"), c("from", "to"))
    stopifnot(!anyDuplicated(edges[c("from", "to")]), all(edges$added_trip_traversals >= -1e-8),
      all(nodes$stop_id %in% ctx$weekday$nodes$stop_id))
    old <- match(paste(original$from, original$to), paste(edges$from, edges$to))
    stopifnot(!anyNA(old)); close(edges$cost[old], original$cost)
    close(edges$n_trips / edges$trips_per_hour, rep(budget$sunday_operating_span_hours, nrow(edges)))
    if (strategy != "baseline") {
      # Independent reconstruction using raw sequences and exported trip copies.
      folder <- file.path("data/raw", title_city(city))
      st <- read.csv(file.path(folder, "stop_times.txt"), colClasses = "character", fileEncoding = "UTF-8-BOM")
      st <- st[st$trip_id %in% a$trip_id, ]; st <- st[order(st$trip_id, as.numeric(st$stop_sequence)), ]
      map <- equity_read(file.path("data/processed/merged", paste0(city, "_stop_merge_map.csv")), c("stop_id", "new_id"))
      st$mapped <- map$new_id[match(st$stop_id, map$stop_id)]
      n <- nrow(st); k <- which(st$trip_id[-n] == st$trip_id[-1])
      weights <- a$expected_extra_copies[match(st$trip_id[k], a$trip_id)]
      keep <- st$mapped[k] != st$mapped[k + 1]
      expected <- tapply(weights[keep], paste(st$mapped[k][keep], st$mapped[k + 1][keep]), sum)
      actual <- edges$added_trip_traversals[match(names(expected), paste(edges$from, edges$to))]
      close(actual, unname(expected)); close(sum(edges$added_trip_traversals), sum(expected))
      groups <- split(seq_len(nrow(st)), st$trip_id)
      durations <- vapply(a$trip_id, function(id) {
        rows <- groups[[id]]; first <- rows[1]; last <- tail(rows, 1)
        start <- st$departure_time[first]; if (is.na(start) || start == "") start <- st$arrival_time[first]
        end <- st$arrival_time[last]; if (is.na(end) || end == "") end <- st$departure_time[last]
        (to_sec(end) - to_sec(start)) / 3600
      }, numeric(1))
      close(durations, a$template_duration_hours)
    }
    for (variant in c("exchange_fixed", "service_fixed")) {
      g <- stop_graph(list(nodes = nodes, edges = edges), if (variant == "exchange_fixed") "exchange" else "service")
      reachable <- rowSums(is.finite(igraph::distances(g, mode = "out", weights = NA))) - 1
      bus <- igraph::graph_from_data_frame(edges, directed = TRUE, vertices = nodes)
      frequency <- pmax(igraph::strength(bus, mode = "in", weights = igraph::E(bus)$trips_per_hour),
        igraph::strength(bus, mode = "out", weights = igraph::E(bus)$trips_per_hour))
      score <- as.vector(ctx$kernel[, igraph::V(g)$name, drop = FALSE] %*% (frequency * reachable / ctx$denominator))
      result <- outcomes[outcomes$city == city & outcomes$strategy == strategy & outcomes$variant == variant, ]
      result <- result[match(x$dauid, result$dauid), ]
      close(score, result$scenario_sunday_accessibility)
      stopifnot(all(result$accessibility_gain >= -1e-8), all(is.na(result$loss_pct[result$weekday_accessibility == 0])))
      if (strategy == "untargeted") close(result$scenario_sunday_accessibility, result$baseline_sunday_accessibility * 1.1)
      s <- summary[summary$city == city & summary$strategy == strategy & summary$variant == variant & summary$income_group == "all", ]
      close(weighted.mean(score, x$population), s$mean_access_after)
    }
  }
  # The selected boosts have unchanged paths in this dataset.
  n <- network[network$city == city, ]
  for (field in c("active_stops", "service_edges", "strong_components", "reachable_pair_share_weekday_base",
    "global_efficiency_per_second_weekday_base", "betweenness_centralization", "baseline_hub_pair_loss")) {
    close(n[[field]], rep(n[[field]][n$strategy == "baseline"], nrow(n)))
  }
}
for (p in c("figures/equity/adjusted_income_associations.png", "figures/equity/sunday_improvement_comparison.png",
  "report/integrated_findings.md", "data/processed/integration/integrated_city_results.csv")) stopifnot(file.exists(p), file.info(p)$size > 0)
cat("Equity, equal-budget scenarios, raw-trip lineage, independent accessibility and integration validation passed.\n")
