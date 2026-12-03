# Independently verify keys, spatial alignment and scores in the primary export.
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
suppressPackageStartupMessages({library(sf); library(igraph)})
source("R/lib/network_resilience.R")
source("R/lib/final_accessibility.R")
x <- read_final_accessibility()
all <- read_final_accessibility(include_excluded = TRUE)
legacy <- read.csv("data/processed/census/da_accessibility.csv", colClasses = c(dauid = "character"))
stopifnot(setequal(access_key(all), access_key(legacy)),
  setequal(access_key(x), access_key(all[all$in_system, ])),
  all(is.na(all$weekday_accessibility[!all$in_system])),
  all(is.na(all$sunday_accessibility[!all$in_system])))
geo <- st_read("data/processed/accessibility/da_accessibility.gpkg", quiet = TRUE, layer = "da_accessibility")
geo$dauid <- as.character(geo$dauid)
geo <- geo[match(access_key(x), access_key(geo)), ]
stopifnot(identical(access_key(x), access_key(geo)), st_crs(geo)$epsg == 3005,
  all(st_is_valid(geo)), !any(st_is_empty(geo)))
original <- st_read("data/processed/census/da_accessibility.gpkg", quiet = TRUE, layer = "da_accessibility")
original$dauid <- as.character(original$dauid)
original <- original[match(access_key(x), access_key(original)), ]
matches <- st_equals_exact(geo, original, par = 0)
stopifnot(all(vapply(seq_len(nrow(x)), function(i) i %in% matches[[i]], logical(1))))
loc <- read.csv("data/processed/census/stop_to_da.csv",
  colClasses = c(final_node_id = "character", dauid = "character"))
for (city in resilience_config$cities) {
  index <- which(x$city == city)
  keep <- system_stop_ids(city)
  location <- loc[loc$city == city & loc$final_node_id %in% keep, ]
  node_points <- st_transform(st_as_sf(location, coords = c("longitude", "latitude"), crs = 4326), 3005)
  da_points <- st_point_on_surface(st_geometry(geo[index, ]))
  for (day in c("weekday", "sunday")) {
    net <- restrict_network(read_stop_network(city, day), keep)
    g <- stop_graph(net, "exchange")
    # Unweighted all-pairs path matrix instead of the producer's BFS counts.
    reachable <- rowSums(is.finite(distances(g, mode = "out", weights = NA))) - 1
    frequency <- vapply(V(g)$name, function(id) max(
      sum(net$edges$trips_per_hour[net$edges$from == id]),
      sum(net$edges$trips_per_hour[net$edges$to == id])), numeric(1))
    d <- st_distance(da_points, node_points[match(V(g)$name, location$final_node_id), ])
    d <- matrix(as.numeric(d), nrow = length(index))
    score <- as.vector((exp(-d / 400) * (d <= 800)) %*%
      (frequency * reachable / x$reachability_denominator[index[1]]))
    stopifnot(access_close(score, x[[paste0(day, "_accessibility")]][index]))
  }
  cat(city, ": primary keys, geometry and independently recomputed accessibility verified.\n")
}
if (file.exists("data/processed/da_networks/da_nodes.csv")) {
  bao <- read.csv("data/processed/da_networks/da_nodes.csv", colClasses = c(dauid = "character"))
  stopifnot(setequal(unique(access_key(bao)), access_key(x)))
}
if (file.exists("data/processed/equity/da_analysis.csv")) {
  emmanuel <- read.csv("data/processed/equity/da_analysis.csv", colClasses = c(dauid = "character"))
  emmanuel <- emmanuel[match(access_key(x), access_key(emmanuel)), ]
  stopifnot(all(emmanuel$model_version == final_accessibility_version), all(emmanuel$in_system),
    access_close(emmanuel$weekday_exchange_fixed, x$weekday_accessibility),
    access_close(emmanuel$sunday_exchange_fixed, x$sunday_accessibility),
    access_close(emmanuel$weekday_accessibility, x$weekday_accessibility))
}
cat("Final accessibility and cross-workstream handoff validation passed.\n")
