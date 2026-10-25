# 01b_merge_stops.R   (base R + igraph only)
# Merges stops that are the same place into one node, then rewrites the networks.
#
# RULE: two stops are the same place if they have the SAME NAME and are within
#       `merge_distance_m` metres of each other.
#       (Chains count: if A-B are close and B-C are close, all three merge.)
#
# Run order: 01 -> 01b -> 02 -> 03
#
# Input  (from script 01):  data/processed/clean/<city>_<daytype>_edges.csv / _nodes.csv
# Output (in data/processed/merged/):
#   <city>_<daytype>_edges.csv / _nodes.csv   merged networks (same columns as script 01)
#   <city>_stop_merge_map.csv                 old stop_id -> new stop_id (for the report)
#   merge_sensitivity.csv                     results at several distances (see below)

library(igraph)

# ---- project folder -------------------------------------------------------
# If R is running from inside the R/ folder, step up to the project folder,
# so data/ is found whether you run from the project root or from R/.
if (basename(getwd()) == "R") setwd("..")
if (!dir.exists("data")) {
  stop("Can't find the data/ folder from '", getwd(),
       "'. Open the project with the .Rproj file in the project folder.")
}

# ---- settings -------------------------------------------------------------
in_dir    <- "data/processed/clean"
out_dir   <- "data/processed/merged"
cities    <- c("kelowna", "kamloops", "vernon")
day_types <- c("weekday", "sunday")

merge_distance_m <- 40      # <-- THE SETTING: merge same-name stops within this many metres
strip_bay        <- FALSE   # TRUE = ignore a trailing "Bay B" / "Bay 3" when comparing names,
                            #        so exchange bays with the same exchange name can merge
sensitivity_m    <- c(0, 20, 50, 100, 150)   # distances to compare (0 = no merging)

dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# ---- helpers --------------------------------------------------------------
haversine_m <- function(lat1, lon1, lat2, lon2) {
  r <- 6371000; rad <- pi / 180
  a <- sin((lat2 - lat1) * rad / 2)^2 +
    cos(lat1 * rad) * cos(lat2 * rad) * sin((lon2 - lon1) * rad / 2)^2
  2 * r * asin(pmin(1, sqrt(a)))
}

norm_name <- function(x, strip_bay) {
  x <- tolower(trimws(x))
  x <- gsub("\\s+", " ", x)
  if (strip_bay) x <- sub("\\s+bay\\s*[a-z0-9]+$", "", x)
  x
}

read_network <- function(city, day_type) {
  prefix <- file.path(in_dir, paste0(city, "_", day_type))
  list(
    edges = read.csv(paste0(prefix, "_edges.csv"), stringsAsFactors = FALSE,
                     colClasses = c(from = "character", to = "character")),
    nodes = read.csv(paste0(prefix, "_nodes.csv"), stringsAsFactors = FALSE,
                     colClasses = c(stop_id = "character"))
  )
}

# Build old stop_id -> new stop_id for one city, using stops from BOTH days so the
# weekday and Sunday networks use identical IDs (needed to compare them).
make_map <- function(stops, dist_m, strip_bay) {
  stops$key <- norm_name(stops$stop_name, strip_bay)
  blank <- is.na(stops$key) | stops$key == ""
  stops$key[blank] <- paste0("__noname_", stops$stop_id[blank])   # never merge unnamed stops
  stops$new_id <- stops$stop_id

  if (dist_m > 0) {
    for (idx in split(seq_len(nrow(stops)), stops$key)) {
      if (length(idx) < 2) next
      lat <- stops$lat[idx]; lon <- stops$lon[idx]
      a <- matrix(0, length(idx), length(idx))
      for (i in seq_along(idx)) a[i, ] <- as.numeric(haversine_m(lat[i], lon[i], lat, lon) <= dist_m)
      a[is.na(a)] <- 0
      diag(a) <- 0
      memb <- components(graph_from_adjacency_matrix(a, mode = "undirected"))$membership
      rep_id <- tapply(stops$stop_id[idx], memb, function(v) sort(v)[1])  # keep lowest id
      stops$new_id[idx] <- unname(rep_id[as.character(memb)])
    }
  }
  stops[, c("stop_id", "stop_name", "new_id")]
}

wmean <- function(x, w) {
  ok <- !is.na(x)
  if (!any(ok)) return(NA_real_)
  sum(x[ok] * w[ok]) / sum(w[ok])
}

merge_network <- function(net, map) {
  edges <- net$edges; nodes <- net$nodes

  edges$from <- map$new_id[match(edges$from, map$stop_id)]
  edges$to   <- map$new_id[match(edges$to,   map$stop_id)]
  loops <- edges$from == edges$to            # edge between two stops that became one
  n_loops <- sum(loops)
  edges <- edges[!loops, ]

  # combine edges that now connect the same pair of nodes
  idx <- split(seq_len(nrow(edges)), paste(edges$from, edges$to, sep = " -> "))
  new_edges <- data.frame(
    from           = vapply(idx, function(k) edges$from[k[1]], character(1)),
    to             = vapply(idx, function(k) edges$to[k[1]],   character(1)),
    n_trips        = vapply(idx, function(k) sum(edges$n_trips[k]), numeric(1)),
    # routes can't be re-counted exactly after merging; the max is a lower bound
    n_routes       = vapply(idx, function(k) max(edges$n_routes[k]), numeric(1)),
    avg_travel_sec = vapply(idx, function(k) wmean(edges$avg_travel_sec[k], edges$n_trips[k]), numeric(1)),
    trips_per_hour = vapply(idx, function(k) sum(edges$trips_per_hour[k]), numeric(1)),
    cost           = vapply(idx, function(k) wmean(edges$cost[k], edges$n_trips[k]), numeric(1)),
    stringsAsFactors = FALSE, row.names = NULL
  )

  nodes$new_id <- map$new_id[match(nodes$stop_id, map$stop_id)]
  ni <- split(seq_len(nrow(nodes)), nodes$new_id)
  new_nodes <- data.frame(
    stop_id          = names(ni),
    stop_name        = vapply(ni, function(k) nodes$stop_name[k[1]], character(1)),
    lat              = vapply(ni, function(k) mean(nodes$lat[k], na.rm = TRUE), numeric(1)),
    lon              = vapply(ni, function(k) mean(nodes$lon[k], na.rm = TRUE), numeric(1)),
    n_original_stops = vapply(ni, length, integer(1)),
    stringsAsFactors = FALSE, row.names = NULL
  )
  new_nodes <- new_nodes[new_nodes$stop_id %in% c(new_edges$from, new_edges$to), ]

  list(edges = new_edges, nodes = new_nodes, n_loops = n_loops)
}

net_stats <- function(m, city, day_type, dist_m) {
  g <- graph_from_data_frame(m$edges, directed = TRUE, vertices = m$nodes)
  comp <- components(g, mode = "weak")
  data.frame(
    city, day_type, merge_m = dist_m,
    n_stops        = vcount(g),
    n_edges        = ecount(g),
    stops_merged   = sum(m$nodes$n_original_stops > 1),   # new nodes that combine 2+ stops
    loops_dropped  = m$n_loops,
    n_components   = comp$no,
    lcc_share      = round(max(comp$csize) / vcount(g), 3),
    stringsAsFactors = FALSE
  )
}

# ---- run ------------------------------------------------------------------
distances <- sort(unique(c(0, merge_distance_m, sensitivity_m)))
all_stats <- list()

for (city in cities) {
  nets <- tryCatch(
    setNames(lapply(day_types, function(d) read_network(city, d)), day_types),
    error = function(e) { message("SKIPPED ", city, ": ", conditionMessage(e)); NULL }
  )
  if (is.null(nets)) next

  all_stops <- unique(do.call(rbind, lapply(nets, function(n) n$nodes[, c("stop_id", "stop_name", "lat", "lon")])))
  all_stops <- all_stops[!duplicated(all_stops$stop_id), ]

  for (dist_m in distances) {
    map <- make_map(all_stops, dist_m, strip_bay)
    for (d in day_types) {
      m <- merge_network(nets[[d]], map)
      all_stats[[length(all_stats) + 1]] <- net_stats(m, city, d, dist_m)

      if (dist_m == merge_distance_m) {             # write files for the chosen setting
        prefix <- file.path(out_dir, paste0(city, "_", d))
        write.csv(m$edges, paste0(prefix, "_edges.csv"), row.names = FALSE)
        write.csv(m$nodes, paste0(prefix, "_nodes.csv"), row.names = FALSE)
      }
    }
    if (dist_m == merge_distance_m) {
      write.csv(map, file.path(out_dir, paste0(city, "_stop_merge_map.csv")), row.names = FALSE)
    }
  }
}

if (length(all_stats) == 0) {
  stop("No networks found in '", in_dir, "'. Run 01_build_stop_networks.R first.")
}

sens <- do.call(rbind, all_stats)
sens <- sens[order(sens$city, sens$day_type, sens$merge_m), ]
write.csv(sens, file.path(out_dir, "merge_sensitivity.csv"), row.names = FALSE)

cat("\nMerged networks written to", out_dir, "using merge_distance_m =", merge_distance_m, "\n")
cat("Compare the rows below: merge_m = 0 is the unmerged baseline.\n\n")
print(sens, row.names = FALSE)
