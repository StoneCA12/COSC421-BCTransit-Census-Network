# 03_census_accessibility.R
# Mridul's Census processing, final-node mapping and accessibility workstream.
#
# METHODOLOGY
# Source: Statistics Canada 2021 Census Profile (BC comprehensive product) and
# 2021 digital Dissemination Area (DA) boundaries. A neighbourhood is a DA.
# Cities are TRANSIT SYSTEMS: Kelowna, Kamloops and Vernon, including their
# regional routes, rather than municipal boundaries. All geometry/distance
# operations use NAD83 / BC Albers, EPSG:3005; input nodes are EPSG:4326.
# Study DAs intersect the union of 1,200 m buffers around each system's final
# weekday/Sunday nodes. Each complete DA is represented by st_point_on_surface.
# A_i = sum_s F_s * R_s * exp(-d_is / 400), for d_is <= 800 metres.
# F_s = max(incoming, outgoing strength), weighted by trips_per_hour.
# R_s = outward reachable OTHER nodes / (that day's vertex count - 1).
# R_s = 0 for a singleton graph; disconnected/isolated nodes remain present.
# Each day uses its own directed graph and vertex count. No score normalization
# is applied before Sunday differences, percentages or ratios are calculated.
#
# Bao inputs (not rebuilt or modified):
#   data/processed/merged/<city>_<weekday|sunday>_{nodes,edges}.csv
#   data/processed/merged/<city>_stop_merge_map.csv
#   data/processed/merged/merge_sensitivity.csv
#   data/processed/clean/<city>_<weekday|sunday>_{nodes,edges}.csv (lineage QC)
#   data/processed/clean/network_summary.csv (representative dates)
# Final IDs are the merged files' stop_id (exported as final_node_id), NOT raw
# GTFS IDs. Bao merges same-name stops within 40 m using a city-wide merge map.
# trips_per_hour is n_trips / full operating span on ONE representative date:
# weekday Tuesday 2026-11-17, Sunday 2026-11-15 in the supplied outputs.
# It is a daily operating-span average, not peak service, a five-day total or
# travel-time cost. Day/city operating spans differ, but units are comparable.
#
# A fixed point per final ID is necessary for a stable day comparison. Prefer
# its weekday merged coordinates, or Sunday if it exists only on Sunday.
# Differences from day-specific coordinates are exported in node_coordinate_qc.
# Missing/suppressed Census values remain NA. No walking routes, transfers,
# timetables, jobs or destination opportunities are inferred by this index.
#
# Run FROM THE REPOSITORY ROOT: Rscript R/03_census_accessibility.R
# Install dependencies once (see README); this script never installs packages.

if (!dir.exists("data/processed/merged") || !dir.exists("data/raw/Census")) {
  stop("Run from the repository root with the downloaded Census inputs present.")
}
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
required <- c("ggplot2", "sf", "dplyr", "tidyr", "readr", "igraph")
missing_packages <- required[!vapply(required, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing_packages)) {
  stop("Install the required R packages once: ", paste(missing_packages, collapse = ", "),
       ". See README.md for the local-library installation command.")
}
suppressPackageStartupMessages({
  library(sf)
  library(dplyr)
  library(tidyr)
  library(readr)
  library(igraph)
  library(ggplot2)
})

cities <- c("kelowna", "kamloops", "vernon")
days <- c("weekday", "sunday")
analysis_crs <- 3005
study_buffer_m <- 1200
max_access_m <- 800
decay_m <- 400
nearest_fallback_m <- 25 # only a small boundary/precision gap can be bridged
out_dir <- "data/processed/census"
figure_dir <- "figures/accessibility"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(figure_dir, recursive = TRUE, showWarnings = FALSE)
started <- Sys.time()
label_city <- function(x) paste0(toupper(substr(x, 1, 1)), substring(x, 2))
save_csv <- function(x, name) write_csv(as.data.frame(x), file.path(out_dir, name), na = "NA")
assert <- function(ok, msg) if (!isTRUE(ok)) stop(msg, call. = FALSE)
require_columns <- function(x, columns, source) {
  assert(all(columns %in% names(x)), paste("Missing columns in", source, ":",
         paste(setdiff(columns, names(x)), collapse = ", ")))
}
# Read IDs as text from the outset; do not repair IDs by numeric coercion.
read_chars <- function(path) {
  assert(file.exists(path), paste("Missing required Bao input:", path))
  x <- read_csv(path, col_types = cols(.default = col_character()),
                show_col_types = FALSE, progress = FALSE, name_repair = "minimal")
  assert(nrow(problems(x)) == 0, paste("CSV parsing problems in", path))
  x
}
as_numeric_checked <- function(x, label, allow_missing = FALSE) {
  value <- suppressWarnings(as.numeric(x))
  invalid <- !is.na(x) & nzchar(trimws(x)) & (is.na(value) | !is.finite(value))
  assert(!any(invalid), paste("Non-numeric/non-finite values in", label))
  if (!allow_missing) assert(!anyNA(value), paste("Missing numeric values in", label))
  value
}

# ---- 1. Discover the Census CSV by schema, including uppercase .CSV files. ----
# The much smaller geography index also ends in CSV; it is not profile data.
# Read only the header and a sample here. Names repeat (SYMBOL) in this product;
# make.unique preserves the FIRST symbol, which describes C1_COUNT_TOTAL.
profile_dir <- "data/raw/Census/profile"
profile_files <- list.files(profile_dir, full.names = TRUE)
schema <- c("CENSUS_YEAR", "DGUID", "ALT_GEO_CODE", "GEO_LEVEL",
            "CHARACTERISTIC_ID", "CHARACTERISTIC_NAME", "C1_COUNT_TOTAL", "SYMBOL")
headers <- list()
inventory <- lapply(profile_files, function(path) {
  csv <- grepl("[.]csv$", path, ignore.case = TRUE)
  # Read the header as a SINGLE line first: read.csv(nrows=0) on a file can
  # still scan ahead through this multi-gigabyte download in some R versions.
  h <- if (csv) {
    connection <- file(path, open = "rt", encoding = "latin1")
    header_line <- readLines(connection, n = 1, warn = FALSE)
    close(connection)
    names(read.csv(text = header_line, nrows = 0, check.names = FALSE))
  } else character()
  headers[[path]] <<- make.unique(h)
  candidate <- csv && all(schema %in% h)
  data.frame(path, bytes = file.info(path)$size, is_csv = csv,
             profile_schema = candidate,
             decision = if (candidate) "profile candidate" else "metadata/index; not analysis input")
}) %>% bind_rows()
save_csv(inventory, "census_input_inventory.csv")
candidates <- inventory$path[inventory$profile_schema]
assert(length(candidates) == 1, paste("Expected one comprehensive Profile CSV by schema; found",
                                     length(candidates), ". See census_input_inventory.csv."))
profile_file <- candidates[[1]]
message("Selected Census Profile by schema: ", profile_file)

# ---- 2. Stream the large file; keep ONLY the three exact characteristics. ----
# This download uses Windows-1252, not UTF-8. Streaming bounded chunks avoids
# holding the multi-gigabyte comprehensive profile in memory. Read fields as
# text so suppressed cells and geographic codes are never converted to zero.
characteristics <- c(
  population = "Population, 2021",
  population_density_km2 = "Population density per square kilometre",
  median_household_income_2020 = "Median total income of household in 2020 ($)"
)
kept_chunks <- list()
geography_chunks <- list()
parse_chunks <- list()
rows_read <- 0
callback <- SideEffectChunkCallback$new(function(x, pos) {
  rows_read <<- rows_read + nrow(x)
  p <- problems(x)
  if (nrow(p)) parse_chunks[[length(parse_chunks) + 1L]] <<- p
  geography_chunks[[length(geography_chunks) + 1L]] <<-
    count(x, CENSUS_YEAR, GEO_LEVEL, name = "rows")
  keep <- x$GEO_LEVEL == "Dissemination area" &
          trimws(x$CHARACTERISTIC_NAME) %in% unname(characteristics)
  keep[is.na(keep)] <- FALSE
  if (any(keep)) kept_chunks[[length(kept_chunks) + 1L]] <<- x[keep, ]
  if (length(geography_chunks) %% 20L == 0) {
    message("  Profile rows scanned: ", format(rows_read, big.mark = ",", scientific = FALSE))
  }
})
invisible(read_csv_chunked(
  profile_file, callback = callback, chunk_size = 150000,
  col_names = headers[[profile_file]], skip = 1,
  col_types = cols_only(CENSUS_YEAR = col_character(), DGUID = col_character(),
    ALT_GEO_CODE = col_character(), GEO_LEVEL = col_character(),
    CHARACTERISTIC_ID = col_character(), CHARACTERISTIC_NAME = col_character(),
    C1_COUNT_TOTAL = col_character(), SYMBOL = col_character()),
  locale = locale(encoding = "Windows-1252"), trim_ws = FALSE, progress = FALSE
))
geography_qc <- bind_rows(geography_chunks) %>%
  group_by(CENSUS_YEAR, GEO_LEVEL) %>% summarise(rows = sum(rows), .groups = "drop")
save_csv(geography_qc, "census_geography_qc.csv")
parse_issues <- bind_rows(parse_chunks)
if (nrow(parse_issues)) {
  save_csv(parse_issues, "census_parsing_issues.csv")
  stop("Census CSV parsing failed. See census_parsing_issues.csv; no records were silently discarded.")
}
profile <- bind_rows(kept_chunks)
assert(nrow(profile) > 0, "No DA characteristics found in the selected CSV.")
assert(all(geography_qc$CENSUS_YEAR == "2021"), "The Profile contains a year other than 2021.")
assert("Province" %in% geography_qc$GEO_LEVEL, "Comprehensive profile lacks Province rows.")
assert(all(profile$GEO_LEVEL == "Dissemination area"), "Non-DA profile rows retained.")
assert(all(grepl("^59[0-9]{6}$", profile$ALT_GEO_CODE)),
       "Expected eight-digit British Columbia DA codes (59......).")
# DGUID is explicitly 2021S0512 + DAUID. Both fields must agree, not just the suffix.
assert(all(profile$DGUID == paste0("2021S0512", profile$ALT_GEO_CODE)),
       "DGUID and ALT_GEO_CODE disagree for a 2021 DA.")
profile <- profile %>% mutate(
  dauid = ALT_GEO_CODE,
  variable = names(characteristics)[match(trimws(CHARACTERISTIC_NAME), characteristics)]
)
characteristic_qc <- profile %>% group_by(variable, CHARACTERISTIC_ID, CHARACTERISTIC_NAME) %>%
  summarise(da_rows = n(), .groups = "drop")
save_csv(characteristic_qc, "census_characteristic_qc.csv")
assert(nrow(characteristic_qc) == 3 && setequal(characteristic_qc$variable, names(characteristics)),
       "Unexpected or ambiguous exact characteristic matches. See census_characteristic_qc.csv.")
duplicate_characteristics <- sum(duplicated(profile[c("dauid", "variable")]))
assert(duplicate_characteristics == 0, "Duplicate DA/characteristic records in Census input.")
assert(all(table(profile$dauid) == 3), "A DA lacks one of the required characteristic rows.")
# Statistics Canada flags x and F suppress totals; '..'/'...' are unavailable.
# E/r flags remain recorded and usable when a numeric total is supplied.
unavailable <- c("", "..", "...", "x", "F")
raw_value <- trimws(profile$C1_COUNT_TOTAL)
raw_flag <- trimws(profile$SYMBOL)
raw_value[raw_value %in% unavailable] <- NA_character_
profile$value <- as_numeric_checked(raw_value, "Census C1_COUNT_TOTAL", allow_missing = TRUE)
profile$value[!is.na(raw_flag) & raw_flag %in% c("x", "F", "..", "...")] <- NA_real_
assert(all(is.na(profile$value) | profile$value >= 0), "Negative Census input value.")
save_csv(profile %>% select(dauid, variable, raw_total = C1_COUNT_TOTAL,
                            symbol = SYMBOL, value), "census_value_flags.csv")
da_attributes <- profile %>% select(dauid, variable, value) %>%
  pivot_wider(names_from = variable, values_from = value) %>% arrange(dauid)
assert(!anyDuplicated(da_attributes$dauid), "Duplicate DAUID in da_attributes.")
save_csv(da_attributes, "da_attributes.csv")
rm(kept_chunks, geography_chunks, parse_chunks, profile)

# ---- 3. Discover the DA shapefile and join ALL BC polygons to Census data. ----
# The supplied file is NATIONAL. Filter by the actual PRUID field, rather than
# treating every national polygon's absent BC-profile join as a data error.
boundary_files <- list.files("data/raw/Census/boundaries", pattern = "[.]shp$",
                             full.names = TRUE, ignore.case = TRUE)
read_boundary_sample <- function(path) {
  # SQL LIMIT is supported by this shapefile driver; n_max is not an st_read
  # argument and can interfere with geometry-column selection via its dots.
  name <- st_layers(path)$name[[1]]
  st_read(path, query = sprintf('SELECT * FROM "%s" LIMIT 1', name), quiet = TRUE)
}
boundary_candidates <- boundary_files[vapply(boundary_files, function(path) {
  "DAUID" %in% names(read_boundary_sample(path))
}, logical(1))]
assert(length(boundary_candidates) == 1, "Expected one boundary shapefile containing DAUID.")
boundary_file <- boundary_candidates[[1]]
for (extension in c("dbf", "shx", "prj")) {
  assert(file.exists(sub("[.]shp$", paste0(".", extension), boundary_file, ignore.case = TRUE)),
         paste("Missing shapefile companion:", extension))
}
layer <- st_layers(boundary_file)$name[[1]]
sample_boundary <- read_boundary_sample(boundary_file)
require_columns(sample_boundary, c("DAUID", "DGUID", "PRUID"), boundary_file)
assert(!is.na(st_crs(sample_boundary)), "Boundary input CRS is undefined.")
national_polygon_count <- st_layers(boundary_file)$features[[1]]
boundaries <- st_read(boundary_file,
  query = sprintf('SELECT * FROM "%s" WHERE PRUID = \'59\'', layer), quiet = TRUE) %>%
  rename(dauid = DAUID) %>% mutate(dauid = as.character(dauid)) %>% st_transform(analysis_crs)
assert(nrow(boundaries) > 0 && all(grepl("^59[0-9]{6}$", boundaries$dauid)),
       "The BC boundary filter did not return valid DAUIDs.")
assert(!anyDuplicated(boundaries$dauid), "Duplicated boundary DAUIDs.")
assert(all(boundaries$DGUID == paste0("2021S0512", boundaries$dauid)),
       "Boundary DGUIDs do not identify the expected 2021 DAs.")
valid_before <- st_is_valid(boundaries)
invalid_boundary_count <- sum(is.na(valid_before) | !valid_before)
if (invalid_boundary_count) {
  message("Repairing ", invalid_boundary_count, " invalid BC geometries with st_make_valid.")
  boundaries <- st_make_valid(boundaries)
}
assert(all(st_is_valid(boundaries)) && !any(st_is_empty(boundaries)),
       "Invalid/empty DA geometry remains after repair.")
boundaries <- boundaries %>% select(dauid, DGUID, LANDAREA) %>%
  left_join(mutate(da_attributes, census_joined = TRUE), by = "dauid")
missing_census_joins <- boundaries %>% st_drop_geometry() %>% filter(is.na(census_joined))
save_csv(missing_census_joins, "unmatched_boundary_das.csv")
attributes_without_polygons <- anti_join(da_attributes, st_drop_geometry(boundaries), by = "dauid")
save_csv(attributes_without_polygons, "census_das_without_boundaries.csv")
message("Boundaries: ", national_polygon_count, " national; ", nrow(boundaries),
        " BC; ", sum(!is.na(boundaries$census_joined)), " Census joins; ",
        nrow(missing_census_joins), " unmatched BC polygons.")
if (nrow(missing_census_joins)) warning("Unmatched BC polygons retained; see unmatched_boundary_das.csv.")

# ---- 4. Audit Bao's merged IDs, edges, frequencies and clean-file lineage. ----
# Clean files are used ONLY to verify the merge map and aggregated frequencies.
# All graph/spatial analysis uses the final MERGED files. No GTFS rebuild occurs.
network_summary <- read_chars("data/processed/clean/network_summary.csv")
merge_sensitivity <- read_chars("data/processed/merged/merge_sensitivity.csv")
require_columns(network_summary, c("city", "day_type", "date"), "network_summary.csv")
nets <- list()
node_rows <- list()
network_qc_rows <- list()
consumed <- c(profile_file, boundary_file, "data/processed/clean/network_summary.csv",
              "data/processed/merged/merge_sensitivity.csv")
for (city in cities) {
  map_path <- file.path("data/processed/merged", paste0(city, "_stop_merge_map.csv"))
  merge_map <- read_chars(map_path)
  require_columns(merge_map, c("stop_id", "new_id"), map_path)
  assert(!anyNA(merge_map$stop_id) && !anyDuplicated(merge_map$stop_id) && !anyNA(merge_map$new_id),
         paste("Invalid merge map for", city))
  assert(all(merge_map$new_id %in% merge_map$stop_id), paste("Nonexistent merge representative for", city))
  consumed <- c(consumed, map_path)
  for (day in days) {
    prefix <- paste0(city, "_", day)
    paths <- file.path("data/processed/merged", paste0(prefix, c("_nodes.csv", "_edges.csv")))
    clean_paths <- file.path("data/processed/clean", paste0(prefix, c("_nodes.csv", "_edges.csv")))
    nodes <- read_chars(paths[[1]])
    edges <- read_chars(paths[[2]])
    clean_nodes <- read_chars(clean_paths[[1]])
    clean_edges <- read_chars(clean_paths[[2]])
    require_columns(nodes, c("stop_id", "stop_name", "lat", "lon", "n_original_stops"), paths[[1]])
    require_columns(edges, c("from", "to", "n_trips", "trips_per_hour"), paths[[2]])
    assert(nrow(nodes) > 0 && !anyNA(nodes$stop_id) && !anyDuplicated(nodes$stop_id),
           paste("Empty network, missing or duplicate final ID:", prefix))
    assert(all(nodes$stop_id %in% merge_map$new_id), paste("Unknown merged stop_id:", prefix))
    nodes <- nodes %>% mutate(city = city, day_type = day, final_node_id = stop_id,
      longitude = as_numeric_checked(lon, paste(prefix, "longitude"), TRUE),
      latitude = as_numeric_checked(lat, paste(prefix, "latitude"), TRUE),
      n_original_stops = as_numeric_checked(n_original_stops, paste(prefix, "merged membership")))
    missing_coordinates <- sum(is.na(nodes$longitude) | is.na(nodes$latitude))
    assert(missing_coordinates == 0, paste("Missing coordinates:", prefix, "; cannot silently omit nodes."))
    assert(all(between(nodes$longitude, -140, -114) & between(nodes$latitude, 48, 61)),
           paste("Coordinates outside a broad BC sanity range:", prefix))
    bad_endpoints <- setdiff(unique(c(edges$from, edges$to)), nodes$stop_id)
    if (length(bad_endpoints)) {
      save_csv(data.frame(city, day_type = day, endpoint = bad_endpoints), "unmatched_edge_endpoints.csv")
      stop("Unknown final edge endpoints in ", prefix, "; see unmatched_edge_endpoints.csv.")
    }
    edges$frequency <- as_numeric_checked(edges$trips_per_hour, paste(prefix, "trips_per_hour"))
    edges$n_trips <- as_numeric_checked(edges$n_trips, paste(prefix, "n_trips"))
    assert(all(edges$frequency > 0 & edges$n_trips > 0), paste("Non-positive edge frequency:", prefix))
    # A constant n_trips / trips_per_hour proves the stored normalization is a
    # single operating span, rather than a mixture of incompatible edge units.
    spans <- edges$n_trips / edges$frequency
    span <- if (length(spans)) median(spans) else NA_real_
    if (length(spans)) assert(max(abs(spans - span)) < 1e-7, paste("Inconsistent operating span:", prefix))

    # Reconstruct final edge IDs from the existing clean outputs and merge map.
    # Dropping mapped self-loops follows Bao's documented merge procedure.
    mapped_ids <- merge_map$new_id[match(clean_nodes$stop_id, merge_map$stop_id)]
    assert(!anyNA(mapped_ids), paste("Clean IDs missing from merge map:", prefix))
    expected_membership <- table(mapped_ids)
    assert(all(nodes$n_original_stops == as.numeric(expected_membership[nodes$stop_id])),
           paste("Final node merge-membership mismatch:", prefix))
    clean_edges <- clean_edges %>% mutate(
      from = merge_map$new_id[match(from, merge_map$stop_id)],
      to = merge_map$new_id[match(to, merge_map$stop_id)],
      frequency = as_numeric_checked(trips_per_hour, paste(prefix, "clean frequency")),
      n_trips = as_numeric_checked(n_trips, paste(prefix, "clean trip count")))
    assert(!anyNA(clean_edges$from) && !anyNA(clean_edges$to), paste("Unmapped clean edge ID:", prefix))
    expected <- clean_edges %>% filter(from != to) %>% group_by(from, to) %>%
      summarise(expected_frequency = sum(frequency), expected_trips = sum(n_trips), .groups = "drop")
    duplicate_edges <- sum(duplicated(edges[c("from", "to")]))
    edges <- edges %>% group_by(from, to) %>%
      summarise(frequency = sum(frequency), n_trips = sum(n_trips), .groups = "drop")
    lineage <- full_join(edges, expected, by = c("from", "to"))
    assert(!anyNA(lineage) && all(abs(lineage$frequency - lineage$expected_frequency) < 1e-8) &&
             all(lineage$n_trips == lineage$expected_trips),
           paste("Merged edge lineage/weight mismatch:", prefix))
    assert(all(unique(c(expected$from, expected$to)) %in% nodes$stop_id),
           paste("Expected edge endpoints missing from final nodes:", prefix))
    # Final nodes with no incident edges are legitimate isolated vertices and
    # must remain available for zero-frequency/reachability calculations.
    source_row <- network_summary %>% filter(.data$city == .env$city, day_type == day)
    assert(nrow(source_row) == 1, paste("Missing/duplicate representative-day metadata:", prefix))
    sensitivity_row <- merge_sensitivity %>% filter(.data$city == .env$city,
                                                    day_type == day, merge_m == "40")
    assert(nrow(sensitivity_row) == 1 && as.integer(sensitivity_row$n_stops) == nrow(nodes) &&
             as.integer(sensitivity_row$n_edges) == nrow(edges), paste("Merge summary mismatch:", prefix))
    nets[[prefix]] <- list(nodes = nodes, edges = edges)
    node_rows[[prefix]] <- nodes
    network_qc_rows[[prefix]] <- data.frame(city, day_type = day, date = source_row$date,
      final_nodes = nrow(nodes), edges = nrow(edges), duplicate_edges_aggregated = duplicate_edges,
      missing_coordinates, unknown_edge_endpoints = length(bad_endpoints),
      lineage_mismatches = 0L, merged_nodes = sum(nodes$n_original_stops > 1),
      operating_span_hours = span, frequency_field = "trips_per_hour")
    consumed <- c(consumed, paths, clean_paths)
  }
}
network_qc <- bind_rows(network_qc_rows)
save_csv(network_qc, "network_input_qc.csv")

# ---- 5. Stable final-node coordinates and transparent coordinate-drift QC. ----
all_day_nodes <- bind_rows(node_rows)
canonical_nodes <- all_day_nodes %>% mutate(day_order = match(day_type, days)) %>%
  arrange(city, final_node_id, day_order) %>% distinct(city, final_node_id, .keep_all = TRUE) %>%
  select(city, final_node_id, stop_name, longitude, latitude, coordinate_source_day = day_type)
node_sf <- st_as_sf(canonical_nodes, coords = c("longitude", "latitude"),
                    crs = 4326, remove = FALSE) %>% st_transform(analysis_crs)
day_points <- st_as_sf(all_day_nodes, coords = c("longitude", "latitude"), crs = 4326) %>%
  st_transform(analysis_crs)
canonical_index <- match(paste(all_day_nodes$city, all_day_nodes$final_node_id),
                          paste(canonical_nodes$city, canonical_nodes$final_node_id))
coordinate_qc <- all_day_nodes %>% select(city, day_type, final_node_id, longitude, latitude) %>%
  mutate(canonical_longitude = canonical_nodes$longitude[canonical_index],
         canonical_latitude = canonical_nodes$latitude[canonical_index],
         canonical_shift_m = as.numeric(st_distance(day_points, node_sf[canonical_index, ],
                                                    by_element = TRUE)))
save_csv(coordinate_qc, "node_coordinate_qc.csv")
assert(all(coordinate_qc$canonical_shift_m <= 40),
       "Shared-node coordinate shifts exceed the original 40 m merge radius; investigate before comparison.")

# ---- 6. Point-in-polygon mapping; a <=25 m fallback is explicitly flagged. ----
# Map to ALL BC polygons before selecting study DAs. On a shared border, choose
# the lexicographically first DAUID for deterministic assignment and record ties.
inside <- st_within(node_sf, boundaries)
map_index <- rep(NA_integer_, nrow(node_sf))
method <- rep("unmatched", nrow(node_sf))
candidate_count <- lengths(inside)
distance_to_da <- rep(NA_real_, nrow(node_sf))
choose_da <- function(index) index[order(boundaries$dauid[index])][[1]]
for (i in which(lengths(inside) > 0)) {
  map_index[i] <- choose_da(inside[[i]])
  method[i] <- "within"
  distance_to_da[i] <- 0
}
remaining <- which(is.na(map_index))
if (length(remaining)) {
  touching <- st_intersects(node_sf[remaining, ], boundaries)
  for (j in which(lengths(touching) > 0)) {
    i <- remaining[j]
    map_index[i] <- choose_da(touching[[j]])
    method[i] <- "boundary_intersects"
    candidate_count[i] <- length(touching[[j]])
    distance_to_da[i] <- 0
  }
}
remaining <- which(is.na(map_index))
if (length(remaining)) {
  nearest <- st_nearest_feature(node_sf[remaining, ], boundaries)
  distances <- as.numeric(st_distance(node_sf[remaining, ], boundaries[nearest, ], by_element = TRUE))
  distance_to_da[remaining] <- distances
  for (j in which(distances <= nearest_fallback_m)) {
    i <- remaining[j]
    map_index[i] <- nearest[j]
    method[i] <- "nearest_within_25m"
    candidate_count[i] <- 1L
  }
}
stop_to_da <- canonical_nodes %>% mutate(dauid = boundaries$dauid[map_index],
  mapping_method = method, mapping_candidates = candidate_count,
  distance_to_da_m = distance_to_da)
save_csv(stop_to_da, "stop_to_da.csv")
save_csv(filter(stop_to_da, mapping_method != "within"), "stop_mapping_exceptions.csv")
stop_mapping_qc <- stop_to_da %>% group_by(city) %>% summarise(
  total_nodes = n(), matched_nodes = sum(!is.na(dauid)), unmatched_nodes = sum(is.na(dauid)),
  percent_matched = 100 * mean(!is.na(dauid)),
  within_nodes = sum(mapping_method == "within"),
  boundary_nodes = sum(mapping_method == "boundary_intersects"),
  nearest_fallback_nodes = sum(mapping_method == "nearest_within_25m"),
  multiple_candidate_nodes = sum(mapping_candidates > 1),
  missing_coordinates = sum(is.na(longitude) | is.na(latitude)), .groups = "drop")
save_csv(stop_mapping_qc, "stop_mapping_qc.csv")
print(stop_mapping_qc)
if (anyNA(stop_to_da$dauid)) warning("Unmatched nodes retained; inspect stop_mapping_exceptions.csv.")

# ---- 7. Select system footprints without arbitrary DA lists. ----
# A DA can legitimately appear in two systems (e.g. a regional airport route).
# The final primary key is city + dauid. Do not silently assign overlap to one.
study_by_city <- lapply(cities, function(city) {
  points <- node_sf[node_sf$city == city, ]
  footprint <- st_union(st_buffer(points, study_buffer_m))
  select_da <- lengths(st_intersects(boundaries, footprint)) > 0
  result <- boundaries[select_da, ]
  result$city <- city
  result
})
study <- bind_rows(study_by_city) %>% arrange(city, dauid)
assert(all(cities %in% study$city), "A city has no selected study DAs.")
assert(!anyDuplicated(st_drop_geometry(study)[c("city", "dauid")]), "Duplicate study city/DA key.")
study$study_system_count <- as.integer(table(study$dauid)[study$dauid])
representative_points <- st_sf(dauid = study$dauid,
                               geometry = st_point_on_surface(st_geometry(study)))
point_polygon_matches <- st_intersects(representative_points, study)
assert(all(vapply(seq_len(nrow(study)), function(i) i %in% point_polygon_matches[[i]], logical(1))),
       "A DA representative point does not intersect its own polygon.")

# ---- 8. Directed weighted graphs, service strength and outward reachability. ----
# Reachability ignores the size of a positive edge weight: it asks whether a
# directed path exists, not whether a trip/timed transfer is feasible.
service_from_graph <- function(g) {
  incoming <- strength(g, mode = "in", weights = E(g)$weight, loops = FALSE)
  outgoing <- strength(g, mode = "out", weights = E(g)$weight, loops = FALSE)
  # ego_size includes the node itself: subtract one before dividing.
  reachable <- if (vcount(g) > 1) {
    (ego_size(g, order = vcount(g) - 1L, mode = "out") - 1) / (vcount(g) - 1)
  } else rep(0, vcount(g))
  data.frame(final_node_id = V(g)$name, incoming_strength = as.numeric(incoming),
    outgoing_strength = as.numeric(outgoing),
    service_frequency = as.numeric(pmax(incoming, outgoing)), reachable_share = reachable)
}
# Known-answer cases exercise a directed terminal, an isolated node, and a
# one-node network. A -> B has weight 5; C is isolated. B retains frequency 5
# even though its outgoing reachability is zero. A reaches 1 of 2 other nodes.
toy <- graph_from_data_frame(data.frame(from = "A", to = "B", weight = 5), directed = TRUE,
                             vertices = data.frame(name = c("A", "B", "C")))
toy_metrics <- service_from_graph(toy)
assert(identical(toy_metrics$service_frequency, c(5, 5, 0)) &&
         identical(toy_metrics$reachable_share, c(0.5, 0, 0)),
       "Directed terminal/isolated-node known-answer check failed.")
singleton <- graph_from_data_frame(data.frame(from = character(), to = character(), weight = numeric()),
                                   directed = TRUE, vertices = data.frame(name = "only"))
singleton_metrics <- service_from_graph(singleton)
assert(singleton_metrics$service_frequency == 0 && singleton_metrics$reachable_share == 0,
       "One-node graph known-answer check failed.")
save_csv(bind_rows(mutate(toy_metrics, test_case = "directed_terminal_and_isolate"),
                   mutate(singleton_metrics, test_case = "singleton")), "network_edge_case_validation.csv")
node_metrics <- list()
reachability_checks <- list()
for (city in cities) {
  for (day in days) {
    key <- paste0(city, "_", day)
    net <- nets[[key]]
    g <- graph_from_data_frame(net$edges[c("from", "to", "frequency")], directed = TRUE,
                               vertices = data.frame(name = net$nodes$final_node_id))
    E(g)$weight <- E(g)$frequency
    metrics <- service_from_graph(g)
    reachable <- metrics$reachable_share
    assert(all(is.finite(reachable) & reachable >= 0 & reachable <= 1), paste("Invalid reachability:", key))
    # Independent path-matrix check catches direction/denominator errors in
    # the ego-based calculation. These city graphs are small enough to do all
    # vertices, rather than sampling. A self-distance of zero is excluded.
    path_matrix <- distances(g, mode = "out", weights = NA)
    reach_check <- if (vcount(g) > 1) (rowSums(is.finite(path_matrix)) - 1) / (vcount(g) - 1) else 0
    reach_error <- max(abs(reachable - reach_check))
    assert(reach_error < 1e-12, paste("Independent reachability check failed:", key))
    reachability_checks[[key]] <- data.frame(city, day_type = day,
      nodes_checked = vcount(g), maximum_reachability_error = reach_error)
    node_metrics[[key]] <- metrics %>% mutate(city = city, day_type = day, network_node_count = vcount(g))
  }
}
node_service <- bind_rows(node_metrics) %>% left_join(stop_to_da, by = c("city", "final_node_id"))
save_csv(node_service, "node_service_metrics.csv")
save_csv(bind_rows(reachability_checks), "reachability_validation.csv")

# ---- 9. DA accessibility: cross-boundary nearby nodes are included. ----
# Descriptive definitions: nearby = all of that day's graph nodes within 800 m;
# active = those nearby nodes with F_s > 0; local frequency = sum of nearby F_s
# without decay/connectivity weights. Nearest active distance searches the full
# city network, so it may exceed 800 m. It is NA only if no active city node exists.
accessibility_rows <- list()
for (city in cities) {
  index <- which(study$city == city)
  da_points <- representative_points[index, ]
  for (day in days) {
    metrics <- node_service %>% filter(.data$city == .env$city, day_type == day)
    stops <- st_as_sf(metrics, coords = c("longitude", "latitude"), crs = 4326) %>%
      st_transform(analysis_crs)
    nearby <- st_is_within_distance(da_points, stops, dist = max_access_m)
    nearest_distance <- rep(NA_real_, nrow(da_points))
    active <- which(metrics$service_frequency > 0)
    if (length(active)) {
      nearest <- st_nearest_feature(da_points, stops[active, ])
      nearest_distance <- as.numeric(st_distance(da_points, stops[active[nearest], ], by_element = TRUE))
    }
    for (j in seq_len(nrow(da_points))) {
      k <- nearby[[j]]
      distance <- if (length(k)) as.numeric(st_distance(da_points[j, ], stops[k, ])) else numeric()
      # Explicit final threshold guards against numerical tolerance at 800 m.
      k <- k[distance <= max_access_m]
      distance <- distance[distance <= max_access_m]
      frequency <- metrics$service_frequency[k]
      score <- sum(frequency * metrics$reachable_share[k] * exp(-distance / decay_m))
      accessibility_rows[[length(accessibility_rows) + 1L]] <- data.frame(city,
        dauid = study$dauid[index[j]], day_type = day, accessibility = score,
        nearby_stops = length(k), active_stops = sum(frequency > 0),
        nearest_active_stop_m = nearest_distance[j], local_frequency = sum(frequency),
        contributing_stops = sum(frequency * metrics$reachable_share[k] > 0))
    }
  }
}
access_long <- bind_rows(accessibility_rows)
access_wide <- access_long %>% pivot_wider(id_cols = c(city, dauid), names_from = day_type,
  values_from = c(accessibility, nearby_stops, active_stops, nearest_active_stop_m,
                  local_frequency, contributing_stops), names_glue = "{day_type}_{.value}")
final_sf <- study %>% left_join(access_wide, by = c("city", "dauid")) %>% mutate(
  accessibility_loss = weekday_accessibility - sunday_accessibility,
  # if_else alone still evaluates division by zero: replace zero denominator first.
  accessibility_loss_pct = 100 * accessibility_loss / na_if(weekday_accessibility, 0),
  retained_accessibility = sunday_accessibility / na_if(weekday_accessibility, 0)
) %>% select(city, dauid, population, population_density_km2, median_household_income_2020,
  weekday_accessibility, sunday_accessibility, accessibility_loss, accessibility_loss_pct,
  retained_accessibility, starts_with("weekday_"), starts_with("sunday_"),
  study_system_count, census_joined, DGUID, LANDAREA)
final <- st_drop_geometry(final_sf)
assert(nrow(final) == nrow(study) && !anyDuplicated(final[c("city", "dauid")]),
       "Final DA rows are missing or duplicated.")
numeric_final <- unlist(final[vapply(final, is.numeric, logical(1))], use.names = FALSE)
assert(!any(is.infinite(numeric_final)) && !any(is.nan(numeric_final)), "Inf/NaN in final dataset.")
assert(!anyNA(final$weekday_accessibility) && !anyNA(final$sunday_accessibility),
       "A study DA lacks day coverage.")
assert(all(final$weekday_accessibility >= 0 & final$sunday_accessibility >= 0), "Negative accessibility.")
save_csv(final, "da_accessibility.csv")
# Independently recompute the entire accessibility table with dense distance
# matrices instead of the sparse 800 m candidate search. Also count contributing
# node/DA pairs across DA boundaries, documenting that borders do not restrict
# access. This validates row alignment, the threshold, decay and day selection.
distance_checks <- list()
for (city in cities) {
  index <- which(study$city == city)
  for (day in days) {
    metrics <- node_service %>% filter(.data$city == .env$city, day_type == day)
    points <- st_as_sf(metrics, coords = c("longitude", "latitude"), crs = 4326) %>%
      st_transform(analysis_crs)
    d <- st_distance(representative_points[index, ], points)
    d <- matrix(as.numeric(d), nrow = length(index), ncol = nrow(points))
    weights <- exp(-d / decay_m) * (d <= max_access_m)
    recalculated <- as.vector(weights %*% (metrics$service_frequency * metrics$reachable_share))
    original <- final[[paste0(day, "_accessibility")]][index]
    error <- max(abs(recalculated - original))
    assert(error < 1e-8, paste("Independent distance-matrix check failed:", city, day))
    cross_boundary <- outer(study$dauid[index], metrics$dauid, "!=")
    contributes <- outer(rep(1, length(index)),
                          metrics$service_frequency * metrics$reachable_share, "*") > 0
    distance_checks[[paste(city, day)]] <- data.frame(city, day_type = day,
      das_checked = length(index), maximum_accessibility_error = error,
      cross_boundary_contributing_pairs = sum(cross_boundary & contributes & d <= max_access_m, na.rm = TRUE))
  }
}
save_csv(bind_rows(distance_checks), "accessibility_validation.csv")
# Replace only our named layer on a rerun, preserving any other GPKG layers.
gpkg <- file.path(out_dir, "da_accessibility.gpkg")
st_write(final_sf, gpkg, layer = "da_accessibility", delete_layer = TRUE, quiet = TRUE)

# ---- 10. Quality control: both city summaries and record-level exceptions. ----
census_qc <- data.frame(scope = "BC", metric = c("profile_rows_scanned", "da_rows_processed",
  "duplicated_dauids", "duplicate_characteristics", "parsing_failures", "non_da_rows_retained",
  "missing_population", "missing_population_density", "missing_median_household_income",
  "national_boundary_polygons", "bc_boundary_polygons", "census_boundary_matches",
  "missing_census_joins", "attributes_without_polygons", "invalid_geometries_repaired"),
  value = c(rows_read, nrow(da_attributes), sum(duplicated(da_attributes$dauid)),
    duplicate_characteristics, nrow(parse_issues), 0, sum(is.na(da_attributes$population)),
    sum(is.na(da_attributes$population_density_km2)), sum(is.na(da_attributes$median_household_income_2020)),
    national_polygon_count, nrow(boundaries), sum(!is.na(boundaries$census_joined)),
    nrow(missing_census_joins), nrow(attributes_without_polygons), invalid_boundary_count))
save_csv(census_qc, "census_qc.csv")
accessibility_qc <- final %>% group_by(city) %>% summarise(
  da_count = n(), duplicated_city_dauids = sum(duplicated(dauid)),
  missing_census_joins = sum(is.na(census_joined)),
  missing_population = sum(is.na(population)),
  missing_population_density = sum(is.na(population_density_km2)),
  missing_median_household_income = sum(is.na(median_household_income_2020)),
  weekday_da_coverage = sum(!is.na(weekday_accessibility)),
  sunday_da_coverage = sum(!is.na(sunday_accessibility)),
  weekday_zero_accessibility = sum(weekday_accessibility == 0),
  sunday_zero_accessibility = sum(sunday_accessibility == 0),
  sunday_gt_weekday = sum(sunday_accessibility > weekday_accessibility + 1e-9),
  zero_weekday_denominators = sum(weekday_accessibility == 0),
  inf_values = sum(vapply(pick(where(is.numeric)), function(x) sum(is.infinite(x)), integer(1))),
  nan_values = sum(vapply(pick(where(is.numeric)), function(x) sum(is.nan(x)), integer(1))),
  .groups = "drop")
service_qc <- node_service %>% group_by(city, day_type) %>% summarise(
  nodes = n(), zero_frequency_nodes = sum(service_frequency == 0),
  zero_reachability_nodes = sum(reachable_share == 0),
  mean_reachable_share = mean(reachable_share), .groups = "drop") %>%
  pivot_wider(names_from = day_type,
    values_from = c(nodes, zero_frequency_nodes, zero_reachability_nodes, mean_reachable_share),
    names_glue = "{day_type}_{.value}")
accessibility_qc <- left_join(accessibility_qc, service_qc, by = "city")
save_csv(accessibility_qc, "accessibility_qc.csv")
save_csv(final %>% filter(sunday_accessibility > weekday_accessibility + 1e-9), "sunday_increase_das.csv")
save_csv(final %>% filter(weekday_accessibility == 0 | sunday_accessibility == 0), "zero_accessibility_das.csv")
save_csv(final %>% filter(is.na(population) | is.na(population_density_km2) |
                           is.na(median_household_income_2020)), "missing_study_census_values.csv")
save_csv(final %>% filter(study_system_count > 1), "overlapping_system_das.csv")
print(accessibility_qc)
if (any(accessibility_qc$missing_median_household_income > 0))
  warning("Study DAs have missing/suppressed income values. NA is retained; see missing_study_census_values.csv.")
if (any(accessibility_qc$sunday_gt_weekday > 0))
  warning("Some DAs have higher Sunday accessibility. Values retained; see sunday_increase_das.csv.")

# ---- 11. Maps: shared fill scales, independent spatial frames per system. ----
# ggplot facet_wrap + coord_sf cannot freely scale panels. Instead translate
# each projected system into a common panel frame (metres remain metres), use
# one facet scale, and label these as local map frames. This avoids national
# spacing, preserves geometry/scale, and permits a common comparative legend.
map_sf <- final_sf
for (city in cities) {
  k <- which(map_sf$city == city)
  bb <- st_bbox(map_sf[k, ])
  offset <- c((bb[["xmin"]] + bb[["xmax"]]) / 2, (bb[["ymin"]] + bb[["ymax"]]) / 2)
  st_geometry(map_sf)[k] <- st_geometry(map_sf[k, ]) - offset
}
# Translations are solely a plotting device; the exported GPKG remains EPSG:3005.
st_crs(map_sf) <- NA
map_sf$city <- factor(label_city(map_sf$city), levels = label_city(cities))
base_map <- ggplot(map_sf) + geom_sf(color = "white", linewidth = 0.08) +
  facet_wrap(~city, nrow = 1) +
  coord_sf(datum = NA) + theme_void(base_size = 11) +
  theme(strip.text = element_text(face = "bold", size = 13),
        plot.title = element_text(face = "bold", size = 17),
        plot.subtitle = element_text(size = 10), legend.position = "bottom",
        legend.key.width = grid::unit(28, "mm"),
        plot.caption = element_text(hjust = 0, size = 8), plot.margin = margin(12, 12, 12, 12))
weekday_map <- base_map + aes(fill = weekday_accessibility) +
  scale_fill_viridis_c(option = "C", trans = "sqrt", name = "Accessibility index (sqrt display)") +
  labs(title = "Weekday transit accessibility", subtitle =
    "DA points: nodes within 800 m; frequency × directed reachability × distance decay",
    caption = "2021 Census DAs; representative Tuesday 2026-11-17. Shared colour and spatial scales; local map frames.\nComplete DAs selected within 1,200 m of system nodes. Straight-line access; 400 m decay constant.")
ggsave(file.path(figure_dir, "weekday_accessibility.png"), weekday_map,
       width = 14, height = 7.5, dpi = 220, bg = "white")
loss_values <- final$accessibility_loss_pct[is.finite(final$accessibility_loss_pct)]
loss_limit <- if (length(loss_values)) max(100, abs(loss_values)) else 100
loss_map <- base_map + aes(fill = accessibility_loss_pct) +
  scale_fill_gradient2(low = "#2166AC", mid = "#F7F7F7", high = "#B2182B",
    midpoint = 0, limits = c(-loss_limit, loss_limit), na.value = "#BDBDBD",
    name = "Accessibility loss (%)") +
  labs(title = "Sunday accessibility loss", subtitle =
    "100 × (weekday − Sunday) / weekday; positive = loss, negative = Sunday increase",
    caption = "Representative dates: Tuesday 2026-11-17 and Sunday 2026-11-15. Shared colour and spatial scales; local map frames.\nGrey = undefined percentage where weekday access is zero. Scores are not normalized separately by city or day.")
ggsave(file.path(figure_dir, "sunday_accessibility_loss.png"), loss_map,
       width = 14, height = 7.5, dpi = 220, bg = "white")

# ---- 12. Read-back verification, input manifest and reproducible run report. ----
read_back <- read_csv(file.path(out_dir, "da_accessibility.csv"),
                      col_types = cols(dauid = col_character()), show_col_types = FALSE)
spatial_back <- st_read(gpkg, layer = "da_accessibility", quiet = TRUE)
assert(nrow(read_back) == nrow(final) && nrow(spatial_back) == nrow(final), "Output row-count mismatch.")
assert(st_crs(spatial_back)$epsg == analysis_crs, "GeoPackage has an incorrect CRS.")
assert(identical(read_back$dauid, final$dauid) &&
         isTRUE(all.equal(read_back$weekday_accessibility, final$weekday_accessibility)),
       "CSV round-trip changed IDs or accessibility values.")
consumed <- unique(c(consumed, sub("[.]shp$", ".dbf", boundary_file),
                      sub("[.]shp$", ".shx", boundary_file), sub("[.]shp$", ".prj", boundary_file)))
manifest <- data.frame(path = consumed, bytes = file.info(consumed)$size,
                       modified_utc = format(file.info(consumed)$mtime, tz = "UTC", usetz = TRUE))
save_csv(manifest, "input_manifest.csv")
capture.output(sessionInfo(), file = file.path(out_dir, "session_info.txt"))
report <- c("# Census and transit accessibility run", "",
  paste("Completed (UTC):", format(Sys.time(), tz = "UTC", usetz = TRUE)),
  paste("Profile selected by schema:", profile_file), paste("DA shapefile:", boundary_file), "",
  "Final merged stop_id is exported as final_node_id. All six edge sets passed clean-to-merged lineage checks.",
  "Frequencies are trips_per_hour: one representative date's trip count divided by that system/day's full operating span.",
  "No weekday-total rescaling or separate accessibility normalization was applied.", "",
  sprintf("Profile: %s source rows; %d BC DAs; %d matched BC polygons; %d missing polygon joins.",
    format(rows_read, big.mark = ",", scientific = FALSE), nrow(da_attributes),
    sum(!is.na(boundaries$census_joined)), nrow(missing_census_joins)),
  sprintf("Final table: %d city/DA records, %d distinct DAs. All city/DA keys are unique.",
          nrow(final), n_distinct(final$dauid)),
  sprintf("BC-wide missing values: population %d, density %d, income %d (study counts below).",
    sum(is.na(da_attributes$population)), sum(is.na(da_attributes$population_density_km2)),
    sum(is.na(da_attributes$median_household_income_2020))),
  "Independent all-node path-matrix and all-DA distance-matrix checks passed; see the two *_validation.csv files.", "",
  "## City results", "",
  "| City | DAs | Nodes mapped | Missing population | Missing density | Missing income | Weekday zero access | Sunday zero access | Sunday > weekday |",
  "|---|---:|---:|---:|---:|---:|---:|---:|---:|")
for (city in cities) {
  q <- accessibility_qc[accessibility_qc$city == city, ]
  m <- stop_mapping_qc[stop_mapping_qc$city == city, ]
  report <- c(report, sprintf("| %s | %d | %d/%d (%.2f%%) | %d | %d | %d | %d | %d | %d |",
    label_city(city), q$da_count, m$matched_nodes, m$total_nodes, m$percent_matched,
    q$missing_population, q$missing_population_density, q$missing_median_household_income,
    q$weekday_zero_accessibility, q$sunday_zero_accessibility, q$sunday_gt_weekday))
}
report <- c(report, "", "## Assumptions and limitations", "",
  "- Study areas are regional transit-system footprints: DAs intersect 1,200 m buffers around union-of-days merged nodes.",
  "- Whole intersecting DAs are retained, including rural polygons with representative points far from service; zero access is a valid result.",
  "- The primary key is city + dauid. Overlapping systems may include the same DA; do not pool them as independent neighbourhoods without adjustment.",
  "- A fixed final-node point uses weekday coordinates when available, otherwise Sunday; day-specific shifts are recorded in node_coordinate_qc.csv.",
  sprintf("- %d day-specific node points differ from the fixed point (maximum shift %.2f m).",
          sum(coordinate_qc$canonical_shift_m > 0.001), max(coordinate_qc$canonical_shift_m)),
  "- Mapping uses within, then boundary intersection, then nearest only up to 25 m. Every exception is exported.",
  "- Reachability uses each day's corresponding graph vertex count. Sunday can gain reachable share if its smaller graph is better connected.",
  "- Frequency is an average over operating hours, not total daily departures, peak frequency or unique vehicle counts at an interchange.",
  "- Directional reachability is topological: no transfer schedules, waiting time, walking barriers, travel time or destinations are modeled.",
  "- DA point-on-surface locations are not population-weighted residence locations; straight-line distance is a proxy for walking access.",
  "- Income is measured in 2020, Census geography/population in 2021 and transit schedules in November 2026; this is not a longitudinal causal comparison.",
  "- Suppression/missing Census values remain NA; percentages/ratios are NA when weekday access is zero.",
  "- Sunday increases are retained and listed in sunday_increase_das.csv. No formal equity regressions are fitted here.",
  "- Map frames are translated for faceting, using a common spatial scale and common colour scales; only the display of weekday scores uses sqrt.",
  "", "## Reproduce", "", "```sh", "Rscript R/03_census_accessibility.R", "```", "",
  "See input_manifest.csv for exact Bao inputs and source sizes, the three main QC files for counts, and session_info.txt for package versions.",
  sprintf("Elapsed seconds: %.1f", as.numeric(difftime(Sys.time(), started, units = "secs"))))
writeLines(report, file.path(out_dir, "analysis_report.md"))
expected <- c("da_attributes.csv", "stop_to_da.csv", "da_accessibility.csv", "da_accessibility.gpkg",
              "census_qc.csv", "stop_mapping_qc.csv", "accessibility_qc.csv", "analysis_report.md")
assert(all(file.exists(file.path(out_dir, expected))), "A required analysis output is missing.")
assert(all(file.info(file.path(figure_dir, c("weekday_accessibility.png", "sunday_accessibility_loss.png")))$size > 0),
       "A required figure is missing/empty.")
message("Finished. Outputs: ", out_dir, "; figures: ", figure_dir,
        ". No upstream networks rebuilt; no Git operations performed.")
