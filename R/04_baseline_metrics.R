# Run after building and merging the networks: Rscript R/04_baseline_metrics.R
if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
source("R/lib/baseline_metrics.R")

cities <- c("kelowna", "kamloops", "vernon")
days <- c("weekday", "sunday")
in_dir <- "data/processed/merged"
out_dir <- "data/processed/baseline"
report_dir <- "report"
figure_dir <- "figures/baseline"
construction <- read.csv("data/processed/clean/network_summary.csv")
sensitivity <- read.csv(file.path(in_dir, "merge_sensitivity.csv"))

all_summaries <- all_nodes <- all_components <- all_qc <- all_top <- nets <- list()
for (city in cities) {
  for (day in days) {
    key <- paste(city, day, sep = "/")
    prefix <- file.path(in_dir, paste0(city, "_", day))
    clean_prefix <- file.path("data/processed/clean", paste0(city, "_", day))
    nodes <- read.csv(paste0(prefix, "_nodes.csv"), colClasses = c(stop_id = "character"))
    edges <- read.csv(paste0(prefix, "_edges.csv"), colClasses = c(from = "character", to = "character"))
    clean_nodes <- read.csv(paste0(clean_prefix, "_nodes.csv"), colClasses = c(stop_id = "character"))
    clean_edges <- read.csv(paste0(clean_prefix, "_edges.csv"), colClasses = c(from = "character", to = "character"))
    built <- construction[construction$city == city & construction$day_type == day, ]
    selected <- sensitivity[sensitivity$city == city & sensitivity$day_type == day & sensitivity$merge_m == 40, ]
    stopifnot(nrow(built) == 1, nrow(selected) == 1,
              nrow(clean_nodes) == built$n_stops, nrow(clean_edges) == built$n_edges,
              nrow(nodes) == selected$n_stops, nrow(edges) == selected$n_edges)

    # Trip counts divided by frequency should give the same operating span.
    spans <- clean_edges$n_trips / clean_edges$trips_per_hour
    span_hours <- median(spans)
    stopifnot(is.finite(span_hours), span_hours > 0, all(abs(spans - span_hours) < 1e-8),
              all(abs(edges$n_trips / edges$trips_per_hour - span_hours) < 1e-8))
    result <- baseline_metrics(nodes, edges)
    metadata <- data.frame(city, day_type = day, date = built$date)
    all_summaries[[key]] <- cbind(metadata, n_scheduled_trips = built$n_trips,
      n_scheduled_routes = built$n_routes, operating_span_hours = span_hours, result$summary)
    all_nodes[[key]] <- cbind(metadata, result$nodes)
    all_components[[key]] <- cbind(metadata, result$components)
    top <- head(order(-result$nodes$betweenness, result$nodes$stop_id), 10)
    all_top[[key]] <- cbind(rank = seq_along(top), all_nodes[[key]][top, ])
    imputed <- !is.finite(clean_edges$avg_travel_sec) | clean_edges$avg_travel_sec <= 0
    all_qc[[key]] <- cbind(metadata, data.frame(
      validation_passed = TRUE, raw_nodes = nrow(clean_nodes), raw_edges = nrow(clean_edges),
      final_nodes = nrow(nodes), final_edges = nrow(edges), merge_distance_m = 40,
      merged_stop_groups = sum(nodes$n_original_stops > 1), merge_loops_dropped = selected$loops_dropped,
      clean_edges_with_imputed_cost = sum(imputed), clean_imputed_cost_share = mean(imputed),
      clean_negative_time_edges = sum(clean_edges$avg_travel_sec < 0, na.rm = TRUE),
      clean_missing_time_edges = sum(!is.finite(clean_edges$avg_travel_sec)),
      invalid_final_costs = sum(!is.finite(edges$cost) | edges$cost <= 0),
      operating_span_hours = span_hours))
    nets[[key]] <- list(nodes = nodes, edges = edges)
  }
}
summary_tbl <- do.call(rbind, all_summaries)
node_tbl <- do.call(rbind, all_nodes)
component_tbl <- do.call(rbind, all_components)
qc_tbl <- do.call(rbind, all_qc)
top_tbl <- do.call(rbind, all_top)

# Compare metric values and count the same stops/edges retained on Sunday.
comparison <- overlap <- list()
metrics <- setdiff(names(summary_tbl), c("city", "day_type", "date"))
for (city in cities) {
  wk <- summary_tbl[summary_tbl$city == city & summary_tbl$day_type == "weekday", ]
  su <- summary_tbl[summary_tbl$city == city & summary_tbl$day_type == "sunday", ]
  w <- as.numeric(wk[1, metrics])
  s <- as.numeric(su[1, metrics])
  comparison[[city]] <- data.frame(city, metric = metrics, weekday = w, sunday = s,
    absolute_change = s - w, sunday_to_weekday_ratio = ifelse(w != 0, s / w, NA_real_),
    pct_change = ifelse(w != 0, 100 * (s - w) / w, NA_real_))
  wn <- nets[[paste(city, "weekday", sep = "/")]]
  sn <- nets[[paste(city, "sunday", sep = "/")]]
  overlap[[city]] <- cbind(city, baseline_overlap(wn$nodes, wn$edges, sn$nodes, sn$edges))
}
comparison_tbl <- do.call(rbind, comparison)
overlap_tbl <- do.call(rbind, overlap)

for (d in c(out_dir, report_dir, figure_dir)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
save_csv <- function(x, filename) write.csv(x, file.path(out_dir, filename), row.names = FALSE, na = "NA")
save_csv(summary_tbl, "network_metrics.csv")
save_csv(node_tbl, "node_metrics.csv")
save_csv(component_tbl, "component_sizes.csv")
save_csv(top_tbl, "top_betweenness_stops.csv")
save_csv(comparison_tbl, "weekday_sunday_comparison.csv")
save_csv(overlap_tbl, "weekday_sunday_overlap.csv")
save_csv(qc_tbl, "network_qc.csv")

title_city <- function(x) paste0(toupper(substr(x, 1, 1)), substring(x, 2))
png(file.path(figure_dir, "weekday_sunday_baseline.png"), width = 2100, height = 1600, res = 180)
par(mfrow = c(2, 2), mar = c(3.2, 4.6, 3.2, 1.3), oma = c(1, 0, 3.5, 0), las = 1)
bar_panel <- function(field, title, ylab, multiplier = 1) {
  values <- sapply(cities, function(city) summary_tbl[match(paste(city, days),
    paste(summary_tbl$city, summary_tbl$day_type)), field]) * multiplier
  ymax <- max(values) * 1.23
  pos <- barplot(values, beside = TRUE, names.arg = title_city(cities),
    col = c("#236A86", "#D48A33"), border = NA, ylim = c(0, ymax),
    main = title, ylab = ylab, cex.names = 0.95)
  text(pos, values, labels = if (multiplier == 100) sprintf("%.1f%%", values) else round(values),
       pos = 3, cex = 0.8)
  legend("topright", c("Weekday", "Sunday"), fill = c("#236A86", "#D48A33"),
         border = NA, bty = "n", cex = 0.85)
}
bar_panel("n_nodes", "Active merged stops", "Stops")
bar_panel("n_scheduled_trips", "Scheduled trips per representative day", "Trips")
bar_panel("reachable_pair_share", "Directed reachability", "Ordered pairs reachable (%)", 100)
bar_panel("top5_betweenness_share", "Betweenness concentrated in five stops", "Share of total betweenness (%)", 100)
mtext("BC Transit | weekday and Sunday baseline", outer = TRUE, side = 3, line = 1, cex = 1.35, font = 2)
mtext("40 m same-name stop merging; reachability uses each day's active nodes.",
      outer = TRUE, side = 1, line = 0, cex = 0.85)
invisible(dev.off())

report <- c(
  "# Weekday and Sunday network baseline", "",
  "Run `Rscript R/00_run_network_baseline.R` from the project root to rebuild the networks, metrics and figures.", "",
  paste("Weekday:", unique(construction$date[construction$day_type == "weekday"]),
        "| Sunday:", unique(construction$date[construction$day_type == "sunday"])), "",
  "## Network summary", "",
  "| City | Day | Stops | Edges | Trips | Routes | Mean degree | Density | Weak / strong components | Largest weak (%) | Largest strong (%) | Reachable pairs (%) |",
  "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
for (i in seq_len(nrow(summary_tbl))) {
  s <- summary_tbl[i, ]
  report <- c(report, sprintf("| %s | %s | %d | %d | %d | %d | %.3f | %.5f | %d / %d | %.1f | %.1f | %.1f |",
    title_city(s$city), s$day_type, s$n_nodes, s$n_edges, s$n_scheduled_trips, s$n_scheduled_routes,
    s$mean_total_degree, s$directed_density, s$n_weak_components, s$n_strong_components,
    100 * s$largest_weak_component_share, 100 * s$largest_strong_component_share, 100 * s$reachable_pair_share))
}
report <- c(report, "", "## Paths and hubs", "",
  "| City | Day | Mean path (hops) | Mean path (minutes) | Max finite path (minutes) | Top 5 strength (%) | Top 5 betweenness (%) |",
  "|---|---|---:|---:|---:|---:|---:|")
for (i in seq_len(nrow(summary_tbl))) {
  s <- summary_tbl[i, ]
  report <- c(report, sprintf("| %s | %s | %.2f | %.2f | %.2f | %.1f | %.1f |",
    title_city(s$city), s$day_type, s$mean_shortest_path_hops_reachable,
    s$mean_shortest_path_sec_reachable / 60, s$max_shortest_path_sec_reachable / 60,
    100 * s$top5_strength_share, 100 * s$top5_betweenness_share))
}
report <- c(report, "", "## Method and limitations", "",
  "- Each directed edge connects consecutive stops on an active scheduled trip. Same-name stops within 40 m are merged across both days, including chains; self-loops are removed.",
  "- Degree counts neighbours; total degree adds incoming and outgoing degree. Density is E/[N(N-1)]. Strength sums trips_per_hour, where frequency is trip count divided by the day's operating span. Summed edge frequency counts each trip segment, not unique trips.",
  "- Betweenness and closeness use travel-time cost in seconds. Missing/non-positive clean edge averages receive 60 seconds; merged costs use trip-weighted means. The counts are in network_qc.csv. Waiting, transfer penalties, dwell times and timetable feasibility are excluded.",
  "- Betweenness normalization uses (N-1)(N-2). Reachable-node closeness is r/sum(d), or NA if r=0. Corrected outward closeness multiplies this by r/(N-1). Harmonic centrality averages 1/d over all other stops; unreachable stops contribute zero. Closeness and harmonic values have units of inverse seconds.",
  "- Weak components ignore direction; strong components require paths both ways. Reachability is the share of ordered distinct stop pairs with a directed path. Each day uses its own active stops, so a larger Sunday share does not establish improved accessibility.",
  "- Path averages and maxima include reachable pairs only. Global efficiency averages 1/d over all ordered distinct pairs, with zero for unreachable pairs. Top-five concentration is the share of total strength or betweenness held by the five highest stops for that metric.",
  "- Merging opposite-direction stops can allow transfers between them. Per-edge n_routes after merging is a lower bound, while scheduled trip/route totals come from the construction summary. Component labels are local to each graph.",
  "- CSV shares are 0-1. pct_change is 100*(Sunday-weekday)/weekday, or NA for a zero weekday value. Overlap counts actual shared stop IDs and directed edges.",
  "", "Full results are in data/processed/baseline/: network_metrics.csv, node_metrics.csv, component_sizes.csv, top_betweenness_stops.csv, weekday_sunday_comparison.csv, weekday_sunday_overlap.csv and network_qc.csv.",
  "", "![Weekday and Sunday comparison](../figures/baseline/weekday_sunday_baseline.png)")
writeLines(report, file.path(report_dir, "baseline_metrics.md"))
cat("Baseline results saved to", out_dir, "and", report_dir, "\n")
print(summary_tbl[c("city", "day_type", "n_nodes", "n_edges", "reachable_pair_share")], row.names = FALSE)
