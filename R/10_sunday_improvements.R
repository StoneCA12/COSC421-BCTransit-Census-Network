# RQ5: ONE targeted Sunday route scenario per city, plus a proportional
# untargeted increase with exactly the same added scheduled revenue bus-hours.
if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
source("R/lib/sunday_scenarios.R")
out_dir <- "data/processed/improvements"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
prepared <- equity_prepare()
summaries <- candidates <- budgets <- da_rows <- allocations <- network_rows <- audits <- list()
for (city in equity_config$cities) {
  message("Evaluating Sunday route candidates: ", city)
  ctx <- prepared$contexts[[city]]
  x <- ctx$data
  x$income_tercile <- income_groups(x$median_household_income_2020)
  gtfs <- scenario_gtfs(city, ctx$weekday$nodes$stop_id)
  base <- ctx$sunday
  span <- median(base$edges$n_trips / base$edges$trips_per_hour)
  equity_assert(max(abs(base$edges$n_trips / base$edges$trips_per_hour - span)) < 1e-8, "Inconsistent Sunday span.")
  base_hours <- sum(gtfs$sunday$trips$duration_hours)
  budget <- equity_config$budget_fraction * base_hours
  before <- equity_access(base, ctx$kernel, denominator = ctx$denominator)
  equity_assert(max(abs(before - x$sunday_exchange_fixed)) < 1e-10, "Scenario baseline mismatch.")
  rebuilt <- scenario_route_edges(gtfs$sunday$segments)
  match_edges <- match(paste(base$edges$from, base$edges$to), paste(rebuilt$from, rebuilt$to))
  equity_assert(nrow(rebuilt) == nrow(base$edges) && !anyNA(match_edges) &&
    all(base$edges$n_trips == rebuilt$n_trips[match_edges]), "Raw Sunday templates do not reconstruct merged edge counts.")
  all_routes <- sort(unique(gtfs$weekday$trips$route_id))
  route_results <- route_nets <- route_templates <- list()
  for (route in all_routes) {
    day <- if (route %in% gtfs$sunday$trips$route_id) "sunday" else "weekday"
    trips <- gtfs[[day]]$trips[gtfs[[day]]$trips$route_id == route, ]
    segments <- gtfs[[day]]$segments[gtfs[[day]]$segments$route_id == route, ]
    template_hours <- sum(trips$duration_hours)
    multiplier <- budget / template_hours
    # At most one extra weekday route's observed revenue hours. This rules out
    # spending the whole city budget on implausibly many copies of a tiny route.
    weekday_route_hours <- sum(gtfs$weekday$trips$duration_hours[gtfs$weekday$trips$route_id == route])
    eligible <- budget <= weekday_route_hours + 1e-9
    template <- scenario_route_edges(segments)
    net <- scenario_augment(base, template, multiplier, span, ctx$weekday$nodes)
    after <- equity_access(net, ctx$kernel, denominator = ctx$denominator)
    lower <- scenario_access_summary(x, before, after, "lower")
    all <- scenario_access_summary(x, before, after, "all")
    route_results[[route]] <- data.frame(city, route_id = route, route_name = trips$route_name[1],
      template_day = day, eligible, template_revenue_hours = template_hours,
      maximum_added_revenue_hours = weekday_route_hours, multiplier,
      added_revenue_hours = template_hours * multiplier,
      expected_added_trips = nrow(trips) * multiplier,
      restored_stops = nrow(net$nodes) - nrow(base$nodes),
      objective_lower_income_capped_recovery = lower$population_weighted_capped_recovery,
      objective_per_added_revenue_hour = lower$population_weighted_capped_recovery / budget,
      lower_income_mean_access_gain = lower$mean_access_gain,
      all_income_mean_access_gain = all$mean_access_gain,
      all_income_newly_served_population = all$newly_served_population)
    route_nets[[route]] <- net
    route_templates[[route]] <- list(trips = trips, multiplier = multiplier, day = day)
  }
  ranked <- do.call(rbind, route_results)
  equity_assert(any(ranked$eligible), "No single route can absorb the prespecified service budget.")
  ranked <- ranked[order(!ranked$eligible, -ranked$objective_lower_income_capped_recovery,
    -ranked$all_income_mean_access_gain, ranked$route_id), ]
  ranked$rank <- NA_integer_
  ranked$rank[ranked$eligible] <- seq_len(sum(ranked$eligible))
  chosen <- ranked$route_id[1]
  ranked$selected <- ranked$route_id == chosen
  candidates[[city]] <- ranked
  plans <- list(baseline = base,
    untargeted = scenario_uniform(base, equity_config$budget_fraction),
    targeted = route_nets[[chosen]])
  g0 <- stop_graph(base, "exchange")
  hub <- igraph::V(g0)$name[which.max(igraph::betweenness(g0, directed = TRUE, weights = igraph::E(g0)$cost))]
  for (strategy in names(plans)) {
    plan <- plans[[strategy]]
    selected <- route_templates[[chosen]]
    trips <- if (strategy == "targeted") selected$trips else gtfs$sunday$trips
    multiplier <- switch(strategy, baseline = 0, untargeted = equity_config$budget_fraction, targeted = selected$multiplier)
    added_hours <- sum(trips$duration_hours) * multiplier
    equity_assert(abs(added_hours - if (strategy == "baseline") 0 else budget) < 1e-8, "Comparable service budget failed.")
    budgets[[paste(city, strategy)]] <- data.frame(city, strategy, date = "2026-11-15",
      selected_route_id = if (strategy == "targeted") chosen else NA_character_,
      selected_route_name = if (strategy == "targeted") ranked$route_name[1] else NA_character_,
      template_day = if (strategy == "targeted") selected$day else "sunday",
      baseline_revenue_hours = base_hours, budget_fraction = equity_config$budget_fraction,
      allowed_added_revenue_hours = if (strategy == "baseline") 0 else budget,
      actual_added_revenue_hours = added_hours, expected_added_trips = nrow(trips) * multiplier,
      sunday_operating_span_hours = span, income_lower_cutoff = attr(x$income_tercile, "cuts")[1],
      income_upper_cutoff = attr(x$income_tercile, "cuts")[2])
    allocations[[paste(city, strategy)]] <- data.frame(city, strategy, trip_id = trips$trip_id,
      route_id = trips$route_id, template_day = if (strategy == "targeted") selected$day else "sunday",
      template_duration_hours = trips$duration_hours, expected_extra_copies = multiplier,
      added_revenue_hours = trips$duration_hours * multiplier)
    # These are two measurements of the same scenario, not additional scenarios.
    for (variant in c("exchange_fixed", "service_fixed")) {
      graph_variant <- if (variant == "exchange_fixed") "exchange" else "service"
      a0 <- equity_access(base, ctx$kernel, graph_variant, ctx$denominator)
      after <- equity_access(plan, ctx$kernel, graph_variant, ctx$denominator)
      measure_data <- x
      if (variant == "service_fixed") measure_data$weekday_exchange_fixed <- equity_access(ctx$weekday,
        ctx$kernel, "service", ctx$denominator)
      for (group in c("all", "lower", "middle", "upper", "unknown")) {
        summaries[[paste(city, strategy, variant, group)]] <- cbind(data.frame(city, strategy, variant),
          scenario_access_summary(measure_data, a0, after, group))
      }
      wk <- measure_data$weekday_exchange_fixed
      da_rows[[paste(city, strategy, variant)]] <- data.frame(city, strategy, variant, dauid = x$dauid,
        income_tercile = x$income_tercile, population = x$population,
        median_household_income_2020 = x$median_household_income_2020,
        weekday_accessibility = wk, baseline_sunday_accessibility = a0,
        scenario_sunday_accessibility = after, accessibility_gain = after - a0,
        loss_pct = ifelse(wk > 0, 100 * (1 - after / wk), NA_real_))
      if (strategy == "untargeted") equity_assert(max(abs(after - a0 * (1 + equity_config$budget_fraction))) < 1e-8,
        "Untargeted scaling should be exactly proportional when topology is unchanged.")
      equity_assert(all(after >= a0 - 1e-8), "Positive added service unexpectedly reduced fixed-base access.")
    }
    network_rows[[paste(city, strategy)]] <- cbind(data.frame(city, strategy),
      scenario_network_summary(plan, ctx$weekday, hub))
    export <- plan$edges
    original <- match(paste(export$from, export$to), paste(base$edges$from, base$edges$to))
    export$added_trip_traversals <- export$n_trips - ifelse(is.na(original), 0, base$edges$n_trips[original])
    export$added_trips_per_hour <- export$added_trip_traversals / span
    equity_save(export, file.path(out_dir, "networks"), paste0(city, "_", strategy, "_edges.csv"))
    equity_save(plan$nodes, file.path(out_dir, "networks"), paste0(city, "_", strategy, "_nodes.csv"))
  }
  audits[[city]] <- data.frame(city, reconstructed_sunday_edges = nrow(rebuilt),
    max_edge_trip_count_error = max(abs(base$edges$n_trips - rebuilt$n_trips[match_edges])),
    sunday_revenue_trips = nrow(gtfs$sunday$trips), weekday_revenue_trips = nrow(gtfs$weekday$trips),
    route_candidates = nrow(ranked), eligible_candidates = sum(ranked$eligible),
    selected_scenarios = sum(ranked$selected), budget_verified = TRUE)
}
summary_tbl <- do.call(rbind, summaries)
equity_save(summary_tbl, out_dir, "scenario_summary.csv")
equity_save(do.call(rbind, candidates), out_dir, "route_candidate_evaluation.csv")
equity_save(do.call(rbind, budgets), out_dir, "service_budgets.csv")
equity_save(do.call(rbind, da_rows), out_dir, "da_scenario_accessibility.csv")
equity_save(do.call(rbind, allocations), out_dir, "trip_allocations.csv")
equity_save(do.call(rbind, network_rows), out_dir, "network_comparison.csv")
equity_save(do.call(rbind, audits), out_dir, "scenario_validation.csv")
equity_manifest(c(equity_input_paths(TRUE), "R/10_sunday_improvements.R", "R/lib/sunday_scenarios.R",
  "R/lib/equity_analysis.R", "R/lib/network_resilience.R", "R/lib/gtfs_helpers.R"), out_dir)
print(summary_tbl[summary_tbl$variant == "exchange_fixed" & summary_tbl$income_group %in% c("all", "lower"),
  c("city", "strategy", "income_group", "relative_access_gain_pct", "retention_ratio", "newly_served_population")], row.names = FALSE)
cat("One targeted Sunday scenario per city and equal-budget comparisons saved to", out_dir, "\n")
