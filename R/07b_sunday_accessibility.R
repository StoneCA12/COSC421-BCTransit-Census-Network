# 07b_sunday_accessibility.R
# Kaedyn: how much neighbourhood accessibility each system keeps on Sunday, and how
# far that depends on modelling choices in the accessibility index from 03.
# Run from the project root after 03 and 05: Rscript R/07b_sunday_accessibility.R
# Requires sf (see README); reads 03's GeoPackage instead of the raw Census files.
#
# The index is unchanged: A_i = sum_s F_s * R_s * exp(-d_is / 400) over stops within
# 800 m of the DA's point-on-surface, with F_s = max(in, out) trips_per_hour. Only
# the reachability term R_s and the study area change, one step at a time:
#   published         03 as published: R_s = reachable stops / (that day's stops - 1).
#   system            Vernon limited to its own system (stops and the DAs within
#                     1,200 m of them); Kelowna and Kamloops are unchanged.
#   fixed_denominator R_s = reachable stops / (WEEKDAY stops - 1) on both days, so
#                     the stops Sunday no longer serves count as lost destinations.
#   exchange_fixed    as fixed_denominator, with reachability through exchange bays.
# The published values are recomputed first and must match 03 to within 1e-8.
# Income terciles are descriptive only (within-city DA terciles, unadjusted for
# density); the formal income/density analysis belongs to the equity workstream.
#
# Output (data/processed/sunday/):
#   da_accessibility_variants.csv   one row per city/DA with every variant
#   accessibility_retention.csv     Sunday retention per city and variant
#   accessibility_by_income.csv     the same by within-city income tercile
#   accessibility_validation.csv    recomputed vs published 03 values

if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
if (!requireNamespace("sf", quietly = TRUE)) {
  stop("Install sf once (see README) before running 07b_sunday_accessibility.R.")
}
suppressPackageStartupMessages({
  library(igraph)
  library(sf)
})
source("R/lib/network_resilience.R")
cfg <- resilience_config
out_dir <- "data/processed/sunday"
census_dir <- "data/processed/census"
crs_m <- 3005
max_access_m <- 800
decay_m <- 400
study_buffer_m <- 1200
variants <- c("published", "system", "fixed_denominator", "exchange_fixed")

study <- st_read(file.path(census_dir, "da_accessibility.gpkg"), layer = "da_accessibility", quiet = TRUE)
stopifnot(st_crs(study)$epsg == crs_m)
published <- read.csv(file.path(census_dir, "da_accessibility.csv"), stringsAsFactors = FALSE,
                      colClasses = c(dauid = "character"))
service <- read.csv(file.path(census_dir, "node_service_metrics.csv"), stringsAsFactors = FALSE,
                    colClasses = c(final_node_id = "character", dauid = "character"))
centrality <- read.csv("data/processed/centrality/stop_centrality.csv", stringsAsFactors = FALSE,
                       colClasses = c(stop_id = "character"))
study$dauid <- as.character(study$dauid)
study <- study[match(paste(published$city, published$dauid), paste(study$city, study$dauid)), ]
stopifnot(identical(study$dauid, published$dauid), identical(study$city, published$city))
points <- st_point_on_surface(st_geometry(study))

rows <- list()
validation <- list()
for (city in cfg$cities) {
  keep <- system_stop_ids(city)
  idx <- which(study$city == city)
  # DAs of the city's own system: 03's rule (intersects 1,200 m of a node) with system nodes.
  system_nodes <- unique(service[service$city == city & service$final_node_id %in% keep,
                                 c("final_node_id", "longitude", "latitude")])
  footprint <- st_union(st_buffer(st_transform(st_as_sf(system_nodes, coords = c("longitude", "latitude"),
                                                        crs = 4326), crs_m), study_buffer_m))
  in_system <- lengths(st_intersects(study[idx, ], footprint)) > 0
  n_weekday <- sum(service$city == city & service$day_type == "weekday" & service$final_node_id %in% keep)

  out <- data.frame(city, dauid = study$dauid[idx], in_system,
                    population = published$population[idx],
                    population_density_km2 = published$population_density_km2[idx],
                    median_household_income_2020 = published$median_household_income_2020[idx])
  for (day in cfg$days) {
    m <- service[service$city == city & service$day_type == day, ]
    stops <- st_transform(st_as_sf(m, coords = c("longitude", "latitude"), crs = 4326), crs_m)
    d <- matrix(as.numeric(st_distance(points[idx], stops)), nrow = length(idx))
    w <- exp(-d / decay_m) * (d <= max_access_m)
    n_day <- sum(m$final_node_id %in% keep)
    reach <- function(variant) {
      cent <- centrality[centrality$city == city & centrality$day_type == day & centrality$variant == variant, ]
      reachable <- cent$out_reachable[match(m$final_node_id, cent$stop_id)]
      ifelse(m$final_node_id %in% keep, reachable, 0)
    }
    in_sys <- m$final_node_id %in% keep
    r <- list(
      published = m$reachable_share,
      system = ifelse(in_sys, reach("service") / (n_day - 1), 0),
      fixed_denominator = ifelse(in_sys, reach("service") / (n_weekday - 1), 0),
      exchange_fixed = ifelse(in_sys, reach("exchange") / (n_weekday - 1), 0))
    for (v in variants) {
      frequency <- if (v == "published") m$service_frequency else ifelse(in_sys, m$service_frequency, 0)
      out[[paste0(day, "_", v)]] <- as.vector(w %*% (frequency * r[[v]]))
    }
    error <- max(abs(out[[paste0(day, "_published")]] - published[[paste0(day, "_accessibility")]][idx]))
    validation[[paste(city, day)]] <- data.frame(city, day_type = day, das = length(idx),
                                                 max_abs_difference = error)
    if (error > 1e-8) stop("Recomputed accessibility differs from 03: ", city, " ", day)
  }
  rows[[city]] <- out
}
da_tbl <- do.call(rbind, rows)
for (v in variants) {
  da_tbl[[paste0("retention_", v)]] <- ifelse(da_tbl[[paste0("weekday_", v)]] > 0,
    da_tbl[[paste0("sunday_", v)]] / da_tbl[[paste0("weekday_", v)]], NA_real_)
}

# Population-weighted summaries. A DA counts in a variant if it is in that variant's
# study area; retention statistics use DAs with weekday access and a population.
summarise_access <- function(x, v) {
  wk <- x[[paste0("weekday_", v)]]
  su <- x[[paste0("sunday_", v)]]
  pop <- x$population
  served <- wk > 0 & !is.na(pop)
  ret <- su[served] / wk[served]
  data.frame(das = nrow(x), population = sum(pop, na.rm = TRUE),
             population_without_weekday_access = sum(pop[wk == 0], na.rm = TRUE),
             population_weighted_retention = sum(pop[served] * su[served]) / sum(pop[served] * wk[served]),
             median_da_retention = median(ret),
             population_share_losing_half = sum(pop[served][ret < 0.5]) / sum(pop[served]),
             population_share_losing_all = sum(pop[served][su[served] == 0]) / sum(pop[served]),
             das_with_sunday_gain = sum(su > wk + 1e-9))
}
retention_rows <- income_rows <- list()
for (city in cfg$cities) {
  x_all <- da_tbl[da_tbl$city == city, ]
  for (v in variants) {
    x <- if (v == "published") x_all else x_all[x_all$in_system, ]
    retention_rows[[paste(city, v)]] <- cbind(data.frame(city, variant = v), summarise_access(x, v))
    y <- x[!is.na(x$median_household_income_2020) & !is.na(x$population), ]
    cuts <- quantile(y$median_household_income_2020, c(0, 1 / 3, 2 / 3, 1))
    y$tercile <- cut(y$median_household_income_2020, cuts, include.lowest = TRUE,
                     labels = c("lower", "middle", "upper"))
    for (t in levels(y$tercile)) {
      z <- y[y$tercile == t, ]
      income_rows[[paste(city, v, t)]] <- cbind(data.frame(city, variant = v, income_tercile = t,
        income_min = min(z$median_household_income_2020), income_max = max(z$median_household_income_2020)),
        summarise_access(z, v))
    }
  }
}
retention_tbl <- do.call(rbind, retention_rows)
save_table(da_tbl, out_dir, "da_accessibility_variants.csv")
save_table(retention_tbl, out_dir, "accessibility_retention.csv")
save_table(do.call(rbind, income_rows), out_dir, "accessibility_by_income.csv")
save_table(do.call(rbind, validation), out_dir, "accessibility_validation.csv")
cat("Accessibility results saved to", out_dir, "\n")
print(retention_tbl[c("city", "variant", "das", "population_weighted_retention", "median_da_retention",
                      "population_share_losing_half", "population_share_losing_all")], row.names = FALSE, digits = 3)
