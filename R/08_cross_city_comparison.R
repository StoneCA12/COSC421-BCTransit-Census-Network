# 08_cross_city_comparison.R
# Kaedyn: do hub dependence, redundancy and connectivity help explain why some
# systems keep more on Sunday (RQ4)? Collects structural indicators and Sunday
# outcomes for the three systems into one table. With three cities this is a
# descriptive comparison: cities are ranked on each indicator, not correlated.
# Run from the project root after 05, 06, 07 and 07b: Rscript R/08_cross_city_comparison.R
#
# Structural indicators describe the weekday network; Sunday outcomes compare
# Sunday with weekday. Unless an indicator says otherwise it uses the
# exchange-linked network (path measures) - the service-network values are in
# structure_metrics.csv and the source tables.
#
# Output (data/processed/cross_city/):
#   structure_metrics.csv      redundancy and connectivity per city/day/variant
#   cross_city_indicators.csv  long: dimension, indicator, city, value, rank
#   cross_city_comparison.csv  wide: one row per indicator, one column per city

if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
suppressPackageStartupMessages(library(igraph))
source("R/lib/network_resilience.R")
cfg <- resilience_config
out_dir <- "data/processed/cross_city"
read_output <- function(path) read.csv(path, stringsAsFactors = FALSE)
centralization <- read_output("data/processed/centrality/network_centralization.csv")
impact <- read_output("data/processed/vulnerability/centrality_vs_impact.csv")
attack <- read_output("data/processed/vulnerability/attack_summary.csv")
hubs <- read_output("data/processed/vulnerability/hub_closures.csv")
retention <- read_output("data/processed/sunday/sunday_retention.csv")
stability <- read_output("data/processed/sunday/hub_stability.csv")
null_model <- read_output("data/processed/sunday/sunday_null_model.csv")
access <- read_output("data/processed/sunday/accessibility_retention.csv")
primary_access <- read_output("data/processed/accessibility/city_summary.csv")

# ---- redundancy and connectivity of each network ----------------------------
structure_rows <- list()
for (city in cfg$cities) {
  keep <- system_stop_ids(city)
  for (day in cfg$days) {
    net <- restrict_network(read_stop_network(city, day), keep)
    links <- exchange_links(net$nodes)
    for (variant in cfg$variants) {
      g <- stop_graph(net, variant, links)
      d <- travel_times(g)
      n <- vcount(g)
      reach <- is.finite(d)
      structure_rows[[paste(city, day, variant)]] <- cbind(
        data.frame(city, day_type = day, variant, n_stops = n),
        redundancy_summary(g),
        reachable_pair_share = sum(reach) / (n * (n - 1)),
        largest_strong_share = max(components(g, mode = "strong")$csize) / n,
        mean_travel_min_connected = mean(d[reach]) / 60,
        global_efficiency_per_hour = 3600 * sum(1 / d) / (n * (n - 1)))
    }
  }
}
structure <- do.call(rbind, structure_rows)
save_table(structure, out_dir, "structure_metrics.csv")

# ---- indicators -------------------------------------------------------------
pick <- function(tbl, column, ...) {
  filters <- list(...)
  vapply(cfg$cities, function(city) {
    keep <- tbl$city == city
    for (f in names(filters)) keep <- keep & tbl[[f]] == filters[[f]]
    if (sum(keep) != 1) stop("Expected one row for ", city, " in ", column)
    tbl[[column]][keep]
  }, numeric(1))
}
largest_hub_closure <- vapply(cfg$cities, function(city) {
  h <- hubs[hubs$city == city & hubs$day_type == "weekday" & hubs$variant == "exchange", ]
  if (nrow(h)) max(h$disconnected_share) else NA_real_
}, numeric(1))
wk <- list(day_type = "weekday", variant = "exchange")
indicators <- list(
  # dimension, indicator, higher_is (more resilient / more dependent ...), values
  list("hub dependence", "Betweenness centralization (Freeman)", "more hub-dependent",
       pick(centralization, "betweenness_centralization", day_type = "weekday", variant = "exchange")),
  list("hub dependence", "Share of shortest paths through the top stop", "more hub-dependent",
       pick(centralization, "max_betweenness_normalized", day_type = "weekday", variant = "exchange")),
  list("hub dependence", "Top-5 stops' share of all betweenness", "more hub-dependent",
       pick(centralization, "top5_betweenness_share", day_type = "weekday", variant = "exchange")),
  list("hub dependence", "Largest single-stop disconnection (share of pairs)", "more hub-dependent",
       pick(impact, "max_disconnected_share", day_type = "weekday", variant = "exchange")),
  list("hub dependence", "Largest exchange-closure disconnection (share of pairs)", "more hub-dependent",
       largest_hub_closure),
  list("hub dependence", "Pairs lost after targeted removal of 2% of stops", "more hub-dependent",
       1 - pick(attack, "pair_retention_02pct", day_type = "weekday", variant = "exchange",
                strategy = "adaptive_betweenness")),
  list("hub dependence", "Pairs lost after random removal of 2% of stops", "more fragile",
       1 - pick(attack, "pair_retention_02pct", day_type = "weekday", variant = "exchange",
                strategy = "random")),
  list("redundancy", "Independent cycles per 100 stops", "more redundant",
       pick(structure, "cycles_per_100_stops", day_type = "weekday", variant = "exchange")),
  list("redundancy", "Meshedness (alpha index)", "more redundant",
       pick(structure, "alpha_meshedness", day_type = "weekday", variant = "exchange")),
  list("redundancy", "Stops in the largest biconnected block", "more redundant",
       pick(structure, "largest_biconnected_share", day_type = "weekday", variant = "exchange")),
  list("redundancy", "Articulation (cut) stops", "less redundant",
       pick(structure, "articulation_share", day_type = "weekday", variant = "exchange")),
  list("redundancy", "Stops whose removal disconnects any pair", "less redundant",
       pick(impact, "share_of_stops_disconnecting_any_pair", day_type = "weekday", variant = "exchange")),
  list("redundancy", "Links served by two or more routes", "more redundant",
       pick(structure, "multi_route_link_share", day_type = "weekday", variant = "exchange")),
  list("redundancy", "Two-way (reciprocated) links", "more redundant",
       pick(structure, "reciprocity", day_type = "weekday", variant = "exchange")),
  list("connectivity", "Reachable stop pairs, service network", "more connected",
       pick(structure, "reachable_pair_share", day_type = "weekday", variant = "service")),
  list("connectivity", "Reachable stop pairs, exchange-linked", "more connected",
       pick(structure, "reachable_pair_share", day_type = "weekday", variant = "exchange")),
  list("connectivity", "Mean travel time between connected stops (min)", "less efficient",
       pick(structure, "mean_travel_min_connected", day_type = "weekday", variant = "exchange")),
  list("connectivity", "Global efficiency (1/h)", "more efficient",
       pick(structure, "global_efficiency_per_hour", day_type = "weekday", variant = "exchange")),
  list("Sunday outcome", "Scheduled trips kept", "more retained",
       pick(retention, "trip_retention", variant = "exchange")),
  list("Sunday outcome", "Average hourly frequency kept", "more retained",
       pick(retention, "frequency_retention", variant = "exchange")),
  list("Sunday outcome", "Stops kept", "more retained",
       pick(retention, "stop_retention", variant = "exchange")),
  list("Sunday outcome", "Weekday stop pairs still connected", "more retained",
       pick(retention, "pair_retention", variant = "exchange")),
  list("Sunday outcome", "Pairs among Sunday stops still connected", "more retained",
       pick(retention, "pair_retention_retained_stops", variant = "exchange")),
  list("Sunday outcome", "Travel-time efficiency kept", "more retained",
       pick(retention, "efficiency_retention", variant = "exchange")),
  list("Sunday outcome", "Pairs among Sunday stops at least 25% slower", "more degraded",
       pick(retention, "share_pairs_25pct_slower", variant = "exchange")),
  list("Sunday outcome", "Accessibility kept (03 as published)", "more retained",
       pick(access, "population_weighted_retention", variant = "published")),
  list("Sunday outcome", "Accessibility kept (system, fixed denominator, exchange-linked)", "more retained",
       pick(primary_access, "ratio_of_population_weighted_access")),
  list("Sunday outcome", "Residents with weekday access losing all access (exchange-linked)", "more degraded",
       pick(primary_access, "share_weekday_served_population_losing_all")),
  list("Sunday structure", "Betweenness centralization on Sunday", "more hub-dependent",
       pick(stability, "sunday_betweenness_centralization", variant = "exchange")),
  list("Sunday structure", "Top-10 hubs unchanged on Sunday (of 10)", "more stable",
       pick(stability, "top10_overlap", variant = "exchange")),
  list("Sunday structure", "Robustness R10 to targeted removal, weekday", "more robust",
       pick(attack, "robustness_R10", day_type = "weekday", variant = "exchange", strategy = "adaptive_betweenness")),
  list("Sunday structure", "Robustness R10 to targeted removal, Sunday", "more robust",
       pick(attack, "robustness_R10", day_type = "sunday", variant = "exchange", strategy = "adaptive_betweenness")),
  list("Sunday structure", "Sunday stop loss vs random loss of as many stops (pairs kept)", "more benign",
       pick(null_model, "sunday_stop_loss", variant = "exchange", metric = "connected_pair_retention") -
         pick(null_model, "random_mean", variant = "exchange", metric = "connected_pair_retention"))
)

good_when_high <- c("more resilient", "more redundant", "more connected", "more efficient",
                    "more retained", "more stable", "more robust", "more benign")
long <- do.call(rbind, lapply(indicators, function(x) {
  values <- x[[4]]
  # rank 1 = the most resilient city on this indicator (ties share a rank)
  score <- if (x[[3]] %in% good_when_high) -values else values
  data.frame(dimension = x[[1]], indicator = x[[2]], higher_means = x[[3]], city = cfg$cities,
             value = unname(values), resilience_rank = rank(score, ties.method = "min", na.last = "keep"))
}))
wide <- reshape(long[c("dimension", "indicator", "higher_means", "city", "value", "resilience_rank")],
                idvar = c("dimension", "indicator", "higher_means"), timevar = "city", direction = "wide")
rownames(wide) <- NULL
save_table(long, out_dir, "cross_city_indicators.csv")
save_table(wide, out_dir, "cross_city_comparison.csv")
cat("Cross-city comparison saved to", out_dir, "\n")
print(wide[c("indicator", paste0("value.", cfg$cities))], row.names = FALSE, digits = 3)
