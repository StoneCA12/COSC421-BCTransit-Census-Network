# 01_build_stop_networks.R   (base R + igraph only)
# Builds weekday and Sunday stop networks from extracted BC Transit GTFS feeds.
#
# Project layout (paths are relative to the project folder, NOT the R/ folder):
#   data/raw/kelowna/    (agency.txt, stops.txt, stop_times.txt, trips.txt, ...)
#   data/raw/kamloops/
#   data/raw/vernon/
#   R/                   (this script)
#
# Output (in data/processed/clean/):
#   <city>_<daytype>_edges.csv, <city>_<daytype>_nodes.csv,
#   <city>_<daytype>_shapes.csv, network_summary.csv
#
# Baseline run order: 01 -> 01b -> 02 -> 04

library(igraph)

# ---- project folder -------------------------------------------------------
# If R is running from inside the R/ folder, step up to the project folder,
# so data/ is found whether you run from the project root or from R/.
if (basename(getwd()) == "R") setwd("..")
if (!dir.exists("data")) {
  stop("Can't find the data/ folder from '", getwd(),
       "'. Open the project with the .Rproj file in the project folder.")
}
source("R/lib/gtfs_helpers.R")

# ---- settings -------------------------------------------------------------
base_dir <- "data/raw"               # folder that contains the city folders
out_dir  <- "data/processed/clean"

# city label -> pattern that matches your folder name (case-insensitive)
# "^kamloop" matches both "Kamloop" and "Kamloops"
city_folders <- c(kelowna = "^kelowna", kamloops = "^kamloop", vernon = "^vernon")

# One typical weekday (Tue) and Sunday, same dates for every city.
# They must fall inside each feed's service date range, away from holidays.
typical <- list(
  weekday = as.Date("2026-11-17"),
  sunday  = as.Date("2026-11-15")
)

dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# ---- helpers --------------------------------------------------------------
find_folder <- function(pattern) {
  d <- list.dirs(base_dir, recursive = FALSE, full.names = FALSE)
  hit <- d[grepl(pattern, d, ignore.case = TRUE)]
  if (length(hit) == 0) {
    stop("No folder matching '", pattern, "' in '", base_dir, "'")
  }
  file.path(base_dir, hit[1])
}

read_gtfs_file <- function(dir, name) {
  p <- file.path(dir, paste0(name, ".txt"))
  if (!file.exists(p)) return(NULL)
  read.csv(p, colClasses = "character", stringsAsFactors = FALSE,
           check.names = FALSE, fileEncoding = "UTF-8-BOM")
}

build_network <- function(city, day_type) {
  dir <- find_folder(city_folders[[city]])
  day <- typical[[day_type]]

  stops      <- read_gtfs_file(dir, "stops")
  trips      <- read_gtfs_file(dir, "trips")
  stop_times <- read_gtfs_file(dir, "stop_times")
  cal        <- read_gtfs_file(dir, "calendar")
  cal_dates  <- read_gtfs_file(dir, "calendar_dates")

  if (is.null(stops) || is.null(trips) || is.null(stop_times)) {
    stop("stops.txt / trips.txt / stop_times.txt not found in '", dir,
         "'. Are the .txt files directly inside that folder?")
  }
  if (is.null(cal) && is.null(cal_dates)) {
    stop("Neither calendar.txt nor calendar_dates.txt found in '", dir, "'")
  }
  if (anyDuplicated(stops$stop_id) || anyDuplicated(trips$trip_id)) {
    stop("Duplicate stop_id or trip_id in ", dir)
  }
  if (file.exists(file.path(dir, "frequencies.txt"))) {
    stop("Frequency-based GTFS requires trip expansion before construction: ", dir)
  }

  svc <- active_services(cal, cal_dates, day)
  if (length(svc) == 0) {
    stop("No active service on ", day, " in '", dir,
         "'. Check the feed's dates and change `typical`.")
  }

  trips <- trips[trips$service_id %in% svc, ]
  st    <- stop_times[stop_times$trip_id %in% trips$trip_id, ]
  if (!nrow(trips) || nrow(st) < 2 || !all(trips$trip_id %in% st$trip_id)) {
    stop("Active trips have insufficient or missing stop times: ", city, " / ", day_type)
  }
  if (!all(st$stop_id %in% stops$stop_id)) stop("Unknown stop_id in active stop times: ", dir)

  # Save the real paths the buses drive (shapes.txt) for this day, used only for drawing maps
  shapes <- read_gtfs_file(dir, "shapes")
  if (!is.null(shapes) && "shape_id" %in% names(trips)) {
    shp <- shapes[shapes$shape_id %in% unique(trips$shape_id), ]
    shp$seq <- as.numeric(shp$shape_pt_sequence)
    shp <- shp[order(shp$shape_id, shp$seq), ]
    write.csv(data.frame(shape_id = shp$shape_id, seq = shp$seq,
                         lat = as.numeric(shp$shape_pt_lat), lon = as.numeric(shp$shape_pt_lon)),
              file.path(out_dir, paste0(city, "_", day_type, "_shapes.csv")), row.names = FALSE)
  }

  st$seq <- suppressWarnings(as.numeric(st$stop_sequence))
  if (any(!is.finite(st$seq) | st$seq < 0 | st$seq != floor(st$seq)) ||
      anyDuplicated(st[c("trip_id", "seq")])) {
    stop("Invalid or duplicate stop_sequence within a trip: ", dir)
  }
  st$arr <- to_sec(st$arrival_time)
  st$dep <- to_sec(st$departure_time)
  st$arr[is.na(st$arr)] <- st$dep[is.na(st$arr)]   # blanks at non-timepoints
  st$dep[is.na(st$dep)] <- st$arr[is.na(st$dep)]
  st <- st[order(st$trip_id, st$seq), ]

  # consecutive stops within a trip -> directed edge
  n   <- nrow(st)
  i   <- which(st$trip_id[-n] == st$trip_id[-1])
  raw <- data.frame(
    trip_id = st$trip_id[i],
    from    = st$stop_id[i],
    to      = st$stop_id[i + 1],
    travel  = st$arr[i + 1] - st$dep[i],
    stringsAsFactors = FALSE
  )
  raw$route_id <- trips$route_id[match(raw$trip_id, trips$trip_id)]
  raw <- raw[raw$from != raw$to, ]
  if (!nrow(raw)) stop("No non-self consecutive-stop links: ", city, " / ", day_type)

  # operating span of the day, used to turn trip counts into trips per hour
  span_hours <- (max(st$dep, na.rm = TRUE) - min(st$dep, na.rm = TRUE)) / 3600
  if (!is.finite(span_hours) || span_hours <= 0) stop("Invalid operating span: ", dir)

  # merge duplicate edges (several trips/routes use the same stop pair)
  idx   <- split(seq_len(nrow(raw)), paste(raw$from, raw$to, sep = " -> "))
  first <- vapply(idx, function(k) k[1], integer(1))
  edges <- data.frame(
    from           = raw$from[first],
    to             = raw$to[first],
    n_trips        = vapply(idx, length, integer(1)),
    n_routes       = vapply(idx, function(k) length(unique(raw$route_id[k])), integer(1)),
    avg_travel_sec = vapply(idx, function(k) mean(raw$travel[k], na.rm = TRUE), numeric(1)),
    stringsAsFactors = FALSE, row.names = NULL
  )
  edges$trips_per_hour <- edges$n_trips / span_hours
  # cost for path metrics (betweenness/closeness) = travel time, NOT frequency.
  # Missing or non-positive times get a 60 s placeholder (document this!).
  edges$cost <- edges$avg_travel_sec
  edges$cost[is.na(edges$cost) | edges$cost <= 0] <- 60

  ids   <- unique(c(edges$from, edges$to))
  m     <- match(ids, stops$stop_id)
  nodes <- data.frame(
    stop_id   = ids,
    stop_name = stops$stop_name[m],
    lat       = as.numeric(stops$stop_lat[m]),
    lon       = as.numeric(stops$stop_lon[m]),
    stringsAsFactors = FALSE
  )
  if (any(!is.finite(nodes$lat) | abs(nodes$lat) > 90) ||
      any(!is.finite(nodes$lon) | abs(nodes$lon) > 180)) {
    stop("Missing/invalid stop coordinates: ", dir)
  }

  prefix <- file.path(out_dir, paste0(city, "_", day_type))
  write.csv(edges, paste0(prefix, "_edges.csv"), row.names = FALSE)
  write.csv(nodes, paste0(prefix, "_nodes.csv"), row.names = FALSE)

  g    <- graph_from_data_frame(edges, directed = TRUE, vertices = nodes)
  comp <- components(g, mode = "weak")

  data.frame(
    city, day_type, date = as.character(day),
    n_stops           = vcount(g),
    n_edges           = ecount(g),
    n_trips           = length(unique(raw$trip_id)),
    n_routes          = length(unique(raw$route_id)),
    avg_degree        = round(mean(degree(g, mode = "all")), 3),
    density           = round(edge_density(g), 5),
    n_components      = comp$no,
    largest_component = max(comp$csize),
    mean_lat          = round(mean(nodes$lat, na.rm = TRUE), 3),  # sanity check:
    mean_lon          = round(mean(nodes$lon, na.rm = TRUE), 3),  # which city is it?
    stringsAsFactors = FALSE
  )
}

# ---- run all cities x day types -------------------------------------------
results <- list()
for (city in names(city_folders)) {
  for (day_type in names(typical)) {
    results[[length(results) + 1]] <- build_network(city, day_type)
  }
}

summary_tbl <- do.call(rbind, results)
write.csv(summary_tbl, file.path(out_dir, "network_summary.csv"), row.names = FALSE)
print(summary_tbl)
