# Mridul: final shared DA accessibility definition and primary handoff.
# Run from the repository root after 03, 05 and 07b. No raw Census download or
# upstream network rebuild is required. Original 03 and 07b outputs stay intact.
#
# Adopt Bao's confirmed system scope and Kaedyn's exchange_fixed variant, already
# used as Emmanuel's main analysis. For DA i and day t:
# A_it = sum_s max(in_strength_s, out_strength_s) * reachable_others_st /
#        (N_city,weekday - 1) * exp(-d_is/400), d_is <= 800 m.
# Bus frequency is trips_per_hour; walking links add connectivity, no frequency.
# Named exchange transfers: <=200 m, two directions, 1.2 m/s. Each system is the
# largest weak component of its weekday exchange-linked network. This removes
# Shuswap from Vernon. DA representative points and all access distances use
# EPSG:3005, and the original weekday-preferred final-node coordinates from 03.
# DAs intersect 1,200 m system-node buffers. Primary key: city + dauid.
# No per-day/per-city score normalization. No income/density imputation.
# Excluded DAs retain sensitivity values in an audit table; their primary
# scores are NA so they cannot be mistaken for unserved, in-scope DAs.

if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
if (!requireNamespace("sf", quietly = TRUE) || !requireNamespace("igraph", quietly = TRUE))
  stop("Install sf and igraph once as documented in README.md.")
suppressPackageStartupMessages({library(sf); library(igraph)})
source("R/lib/network_resilience.R")
source("R/lib/final_accessibility.R")
out_dir <- final_accessibility_dir
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
read_ids <- function(path) {
  header <- names(read.csv(text = readLines(path, n = 1, warn = FALSE), nrows = 0))
  ids <- intersect(c("dauid", "final_node_id"), header)
  read.csv(path, stringsAsFactors = FALSE, colClasses = setNames(rep("character", length(ids)), ids))
}
write_out <- function(x, name) write.csv(x, file.path(out_dir, name), row.names = FALSE, na = "NA")
legacy <- read_ids("data/processed/census/da_accessibility.csv")
variants <- read_ids("data/processed/sunday/da_accessibility_variants.csv")
locations <- read_ids("data/processed/census/stop_to_da.csv")
study <- st_read("data/processed/census/da_accessibility.gpkg", layer = "da_accessibility", quiet = TRUE)
access_assert(st_crs(study)$epsg == 3005, "DA geometry must use EPSG:3005.")
study$dauid <- as.character(study$dauid)
access_assert(!anyDuplicated(access_key(legacy)) && !anyDuplicated(access_key(variants)) &&
  !anyDuplicated(access_key(study)), "Duplicate input city/DA keys.")
v_index <- match(access_key(legacy), access_key(variants))
g_index <- match(access_key(legacy), access_key(study))
access_assert(!anyNA(v_index) && !anyNA(g_index) && nrow(legacy) == nrow(variants) &&
  nrow(legacy) == nrow(study), "Legacy, sensitivity and spatial DA keys disagree.")
variants <- variants[v_index, ]; study <- study[g_index, ]
points <- st_point_on_surface(st_geometry(study))
rows <- nodes <- metadata <- checks <- list()
for (city in resilience_config$cities) {
  index <- which(legacy$city == city)
  x <- variants[index, ]
  for (column in c("population", "population_density_km2", "median_household_income_2020"))
    access_assert(access_close(x[[column]], legacy[[column]][index]), paste("Source Census mismatch:", column))
  keep <- system_stop_ids(city)
  wk <- restrict_network(read_stop_network(city, "weekday"), keep)
  su <- restrict_network(read_stop_network(city, "sunday"), keep)
  access_assert(all(su$nodes$stop_id %in% wk$nodes$stop_id), "Sunday nodes fall outside the fixed weekday base.")
  loc <- locations[locations$city == city & locations$final_node_id %in% keep, ]
  access_assert(!anyDuplicated(loc$final_node_id) && setequal(loc$final_node_id, keep) && !anyNA(loc$dauid),
    paste("Canonical final-node mapping is incomplete:", city))
  stop_points <- st_transform(st_as_sf(loc, coords = c("longitude", "latitude"), crs = 4326), 3005)
  footprint <- st_union(st_buffer(stop_points, 1200))
  in_system <- lengths(st_intersects(study[index, ], footprint)) > 0
  access_assert(identical(in_system, x$in_system), paste("07b system footprint differs:", city))
  distance <- matrix(as.numeric(st_distance(points[index], stop_points)), nrow = length(index))
  colnames(distance) <- loc$final_node_id
  x$model_version <- final_accessibility_version
  x$accessibility_variant <- "exchange_fixed"
  x$weekday_network_nodes <- nrow(wk$nodes)
  x$sunday_network_nodes <- nrow(su$nodes)
  x$reachability_denominator <- nrow(wk$nodes) - 1L
  access_assert(x$reachability_denominator[1] > 0, "Primary city needs at least two weekday system nodes.")
  for (day in c("weekday", "sunday")) {
    net <- if (day == "weekday") wk else su
    g <- stop_graph(net, "exchange")
    bus <- service_subgraph(g)
    frequency <- pmax(strength(bus, mode = "in", weights = E(bus)$trips_per_hour),
                      strength(bus, mode = "out", weights = E(bus)$trips_per_hour))
    # BFS counts verify connectivity independently of 07b's centrality export.
    reachable <- ego_size(g, order = vcount(g) - 1L, mode = "out") - 1
    reach_share <- reachable / x$reachability_denominator[1]
    ids <- V(g)$name
    d <- distance[, ids, drop = FALSE]
    nearby <- d <= 800
    score <- as.vector((exp(-d / 400) * nearby) %*% (frequency * reach_share))
    expected <- x[[paste0(day, "_exchange_fixed")]]
    error <- max(abs(score - expected))
    access_assert(error <= 1e-8, paste("Independent final-score validation failed:", city, day))
    access_assert(access_close(x[[paste0(day, "_published")]],
      legacy[[paste0(day, "_accessibility")]][index]), "Published sensitivity differs from 03.")
    x[[paste0(day, "_accessibility")]] <- ifelse(in_system, score, NA_real_)
    x[[paste0(day, "_nearby_stops")]] <- rowSums(nearby)
    x[[paste0(day, "_active_stops")]] <- rowSums(sweep(nearby, 2, frequency > 0, "*"))
    x[[paste0(day, "_local_frequency")]] <- as.vector(nearby %*% frequency)
    active <- frequency > 0
    x[[paste0(day, "_nearest_active_stop_m")]] <- if (any(active))
      apply(d[, active, drop = FALSE], 1, min) else NA_real_
    nodes[[paste(city, day)]] <- data.frame(city, day_type = day, final_node_id = ids,
      dauid = loc$dauid[match(ids, loc$final_node_id)], service_frequency = unname(frequency),
      outward_reachable_nodes = reachable, reachable_share = reach_share,
      reachability_denominator = x$reachability_denominator[1], model_version = final_accessibility_version)
    checks[[paste(city, day)]] <- data.frame(city, day_type = day, system_nodes = vcount(g),
      reachability_denominator = x$reachability_denominator[1], das_checked = nrow(x),
      in_system_das = sum(in_system), max_abs_score_error_vs_07b = error,
      unknown_final_node_ids = 0L)
  }
  x$accessibility_loss <- x$weekday_accessibility - x$sunday_accessibility
  denominator <- x$weekday_accessibility
  denominator[!is.na(denominator) & denominator == 0] <- NA_real_
  x$accessibility_loss_pct <- 100 * x$accessibility_loss / denominator
  x$retained_accessibility <- x$sunday_accessibility / denominator
  x$exclusion_reason <- ifelse(in_system, NA_character_, "outside_confirmed_city_system_footprint")
  # Put stable handoff fields first; all four 07b sensitivity variants follow.
  first <- c("city", "dauid", "model_version", "accessibility_variant", "in_system",
    "population", "population_density_km2", "median_household_income_2020",
    "weekday_accessibility", "sunday_accessibility", "accessibility_loss",
    "accessibility_loss_pct", "retained_accessibility", "weekday_network_nodes",
    "sunday_network_nodes", "reachability_denominator")
  rows[[city]] <- x[c(first, setdiff(names(x), first))]
  metadata[[city]] <- data.frame(city, model_version = final_accessibility_version,
    variant = "exchange_fixed", weekday_date = "2026-11-17", sunday_date = "2026-11-15",
    crs_epsg = 3005L, study_buffer_m = 1200, access_cutoff_m = 800, decay_m = 400,
    exchange_max_m = resilience_config$exchange_max_m, walking_speed_m_s = resilience_config$walk_m_per_sec,
    frequency_units = "trips_per_hour_over_representative_day_operating_span",
    service_frequency = "max(incoming_bus_strength,outgoing_bus_strength)",
    reachability = "outward_reachable_other_nodes/(weekday_system_nodes-1)",
    system_scope = "largest_weak_component_of_weekday_exchange_graph",
    primary_das = sum(in_system), excluded_das = sum(!in_system),
    weekday_nodes = nrow(wk$nodes), sunday_nodes = nrow(su$nodes),
    reachability_denominator = nrow(wk$nodes) - 1L)
}
all_das <- do.call(rbind, rows); rownames(all_das) <- NULL
validate_final_accessibility(all_das, include_excluded = TRUE)
primary <- all_das[all_das$in_system, ]; excluded <- all_das[!all_das$in_system, ]
summary <- do.call(rbind, lapply(split(primary, primary$city), summarise_final_accessibility))
# Cross-workstream study areas must agree exactly, not merely have equal counts.
da_nodes <- "data/processed/da_networks/da_nodes.csv"
if (file.exists(da_nodes)) {
  bao <- read_ids(da_nodes)
  access_assert(setequal(unique(access_key(bao)), access_key(primary)), "Bao's DA-network footprint differs from final handoff.")
}
write_out(primary, "da_accessibility.csv")
write_out(all_das, "da_accessibility_all_das.csv")
write_out(excluded, "excluded_das.csv")
write_out(summary, "city_summary.csv")
write_out(do.call(rbind, metadata), "model_definition.csv")
write_out(do.call(rbind, nodes), "node_service_metrics.csv")
write_out(do.call(rbind, checks), "accessibility_validation.csv")
spatial <- st_sf(all_das, geometry = st_geometry(study)[match(access_key(all_das), access_key(study))])
path <- file.path(out_dir, "da_accessibility.gpkg")
st_write(spatial[spatial$in_system, ], path, layer = "da_accessibility", delete_layer = TRUE, quiet = TRUE)
if (nrow(excluded)) st_write(spatial[!spatial$in_system, ], path,
  layer = "excluded_das", delete_layer = TRUE, quiet = TRUE)
inputs <- c("R/07c_finalize_accessibility.R", "R/lib/final_accessibility.R", "R/lib/network_resilience.R",
  "data/processed/census/da_accessibility.csv", "data/processed/census/da_accessibility.gpkg",
  "data/processed/census/stop_to_da.csv", "data/processed/sunday/da_accessibility_variants.csv",
  unlist(lapply(resilience_config$cities, function(city) file.path("data/processed/merged",
    paste0(city, "_", c("weekday_nodes.csv", "weekday_edges.csv", "sunday_nodes.csv", "sunday_edges.csv"))))))
if (file.exists(da_nodes)) inputs <- c(inputs, da_nodes)
write_out(data.frame(path = inputs, bytes = file.info(inputs)$size,
  md5 = unname(tools::md5sum(inputs))), "input_manifest.csv")
write_session_info(file.path(out_dir, "session_info.txt"))
session_path <- file.path(out_dir, "session_info.txt")
writeLines(trimws(readLines(session_path), which = "right"), session_path)
invisible(read_final_accessibility())
round_trip <- st_read(path, layer = "da_accessibility", quiet = TRUE)
access_assert(nrow(round_trip) == nrow(primary) && st_crs(round_trip)$epsg == 3005 &&
  all(st_is_valid(round_trip)), "Final GeoPackage read-back failed.")
message("Final handoff: ", nrow(primary), " city/DA records; ", nrow(excluded), " explicitly excluded.")
print(summary, row.names = FALSE, digits = 4)
