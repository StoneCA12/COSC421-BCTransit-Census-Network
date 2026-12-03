# 12_da_networks.R
# Bao: DA-to-DA neighbourhood graphs for every city x day.
# Run from the project root after 03 and 05: Rscript R/12_da_networks.R
# Requires sf (see README); reads 03's GeoPackage, not the raw Census files.
#
# A node is a 2021 Census Dissemination Area (DA). Two graphs are built:
#
#   Transit DA graph (directed, one per city/day)
#     DA A -> DA B when a bus link goes from a stop in A straight to the next stop
#     in B. Weight = trips_per_hour, summed over those stop links. Walking links
#     between bays of one exchange count as links too (trips_per_hour = 0), so a
#     transfer at an exchange that spans two DAs still connects them.
#     Links that start and end in the same DA become the DA's internal service.
#
#   Border DA graph (undirected, one per city)
#     DA A -- DA B when the two polygons share part of a boundary line (a single
#     touching corner does not count). This is the geography only, no buses.
#     Comparing the two shows neighbouring DAs that the bus does not link.
#
# Network assumptions are the same as the rest of the project (see README,
# "Network assumptions"): stops come from the merged networks in
# data/processed/merged/, exchange bays are joined by walking links
# (R/lib/network_resilience.R), and Vernon is limited to its own system, without
# the Shuswap (Salmon Arm) routes. Stops are placed in DAs with 03's
# stop_to_da.csv. The DAs of a system are the 03 study DAs within 1,200 m of
# that system's stops, so Salmon Arm DAs are left out of Vernon.
#
# Output (data/processed/da_networks/):
#   da_nodes.csv            one row per city/day/DA: Census values and graph metrics
#   da_edges.csv            one row per city/day/directed DA link
#   da_border_links.csv     one row per city/pair of DAs sharing a border, with
#                           whether a bus links them on each day
#   da_network_summary.csv  one row per city/day: size, density, components, reach
#   da_border_summary.csv   one row per city/day: how many neighbours the bus links
#   da_assortativity.csv    one row per city/day/attribute: assortativity by income
#                           and by density, with a permutation p-value
# Figures: figures/da_networks/<city>_da_network.png

if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
if (!requireNamespace("sf", quietly = TRUE) || !requireNamespace("ggplot2", quietly = TRUE)) {
  stop("Install sf and ggplot2 once (see README) before running 12_da_networks.R.")
}
suppressPackageStartupMessages({
  library(igraph)
  library(sf)
  library(ggplot2)
})
source("R/lib/network_resilience.R")
cfg <- resilience_config
census_dir <- "data/processed/census"
out_dir <- "data/processed/da_networks"
fig_dir <- "figures/da_networks"
crs_m <- 3005            # BC Albers, metres (same as 03)
study_buffer_m <- 1200   # same study-area rule as 03
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(fig_dir, recursive = TRUE, showWarnings = FALSE)

# ---- inputs ----------------------------------------------------------------
study <- st_read(file.path(census_dir, "da_accessibility.gpkg"), layer = "da_accessibility", quiet = TRUE)
stopifnot(st_crs(study)$epsg == crs_m)
study$dauid <- as.character(study$dauid)
stop_da <- read.csv(file.path(census_dir, "stop_to_da.csv"), stringsAsFactors = FALSE,
                    colClasses = c(final_node_id = "character", dauid = "character"))

census_cols <- c("population", "population_density_km2", "median_household_income_2020")

# ---- helpers ---------------------------------------------------------------
# Study DAs of one city that lie within 1,200 m of any of its system stops.
system_das <- function(city, keep) {
  nodes <- do.call(rbind, lapply(cfg$days, function(d) read_stop_network(city, d)$nodes))
  nodes <- nodes[nodes$stop_id %in% keep & !duplicated(nodes$stop_id), ]
  pts <- st_transform(st_as_sf(nodes, coords = c("lon", "lat"), crs = 4326), crs_m)
  area <- st_union(st_buffer(pts, study_buffer_m))
  das <- study[study$city == city, ]
  das[lengths(st_intersects(das, area)) > 0, ]
}

# DA of each stop, from 03's stop_to_da.csv.
da_of <- function(city, stop_ids) {
  m <- stop_da[stop_da$city == city, ]
  stop_da_id <- m$dauid[match(stop_ids, m$final_node_id)]
  if (anyNA(stop_da_id)) stop("Stops without a DA in stop_to_da.csv: ", city)
  stop_da_id
}

# Collapse the stop graph (exchange variant) into a directed DA graph.
build_da_graph <- function(city, day, keep, das) {
  net <- restrict_network(read_stop_network(city, day), keep)
  g_stop <- stop_graph(net, "exchange")
  e <- as_data_frame(g_stop, what = "edges")
  e$from_da <- da_of(city, e$from)
  e$to_da <- da_of(city, e$to)
  stopifnot(all(c(e$from_da, e$to_da) %in% das$dauid))

  # stops active that day and service that stays inside each DA
  stops_in_da <- table(da_of(city, net$nodes$stop_id))
  inside <- e[e$from_da == e$to_da, ]
  internal_tph <- tapply(inside$trips_per_hour, inside$from_da, sum)

  # links between two different DAs, combined per DA pair
  cross <- e[e$from_da != e$to_da, ]
  pair <- paste(cross$from_da, cross$to_da)
  idx <- split(seq_len(nrow(cross)), pair)
  edges <- data.frame(
    from = vapply(idx, function(k) cross$from_da[k[1]], character(1)),
    to = vapply(idx, function(k) cross$to_da[k[1]], character(1)),
    trips_per_hour = vapply(idx, function(k) sum(cross$trips_per_hour[k]), numeric(1)),
    n_bus_links = vapply(idx, function(k) sum(cross$type[k] == "service"), integer(1)),
    n_walk_links = vapply(idx, function(k) sum(cross$type[k] == "walk"), integer(1)),
    stringsAsFactors = FALSE, row.names = NULL
  )

  nodes <- st_drop_geometry(das)[, c("dauid", census_cols)]
  names(nodes)[1] <- "name"
  nodes$n_stops <- as.integer(stops_in_da[nodes$name])
  nodes$n_stops[is.na(nodes$n_stops)] <- 0L
  nodes$internal_trips_per_hour <- as.numeric(internal_tph[nodes$name])
  nodes$internal_trips_per_hour[is.na(nodes$internal_trips_per_hour)] <- 0

  list(graph = graph_from_data_frame(edges, directed = TRUE, vertices = nodes),
       stop_links = e)
}

# Graph metrics for every DA. Betweenness counts DA-to-DA hops (unweighted).
da_metrics <- function(g) {
  served <- V(g)$n_stops > 0
  n_served <- sum(served)
  reach_out <- ego_size(g, order = vcount(g), mode = "out") - 1
  data.frame(
    dauid = V(g)$name,
    served = served,
    in_degree = degree(g, mode = "in"),
    out_degree = degree(g, mode = "out"),
    in_strength = strength(g, mode = "in", weights = E(g)$trips_per_hour),
    out_strength = strength(g, mode = "out", weights = E(g)$trips_per_hour),
    betweenness = betweenness(g, directed = TRUE, weights = NA),
    betweenness_normalized = betweenness(g, directed = TRUE, weights = NA, normalized = TRUE),
    out_reachable_das = reach_out,
    out_reachable_share = if (n_served > 1) ifelse(served, reach_out / (n_served - 1), NA) else NA,
    stringsAsFactors = FALSE
  )
}

# Network summary. Components and reach are measured among served DAs only, since
# a DA with no stop that day cannot be linked by definition.
da_summary <- function(g, city, day) {
  served <- V(g)$n_stops > 0
  gs <- induced_subgraph(g, which(served))
  weak <- components(gs, mode = "weak")
  strong <- components(gs, mode = "strong")
  n <- vcount(gs)
  reach <- sum(ego_size(gs, order = n, mode = "out") - 1)
  data.frame(
    city, day_type = day,
    system_das = vcount(g),
    served_das = n,
    unserved_das = vcount(g) - n,
    served_population_share = round(sum(V(g)$population[served], na.rm = TRUE) /
                                      sum(V(g)$population, na.rm = TRUE), 4),
    da_links = ecount(g),
    bus_da_links = sum(E(g)$n_bus_links > 0),
    walk_only_da_links = sum(E(g)$n_bus_links == 0),
    density = round(edge_density(gs), 5),
    mean_total_degree = round(mean(degree(gs, mode = "all")), 3),
    reciprocity = round(reciprocity(gs), 4),
    weak_components = weak$no,
    largest_weak_share = round(max(weak$csize) / n, 4),
    strong_components = strong$no,
    largest_strong_share = round(max(strong$csize) / n, 4),
    reachable_pair_share = round(reach / (n * (n - 1)), 4),
    total_trips_per_hour_between_das = round(sum(E(g)$trips_per_hour), 3),
    total_trips_per_hour_inside_das = round(sum(V(g)$internal_trips_per_hour), 3),
    stringsAsFactors = FALSE
  )
}

# Assortativity: do DAs with similar values link to each other? For a directed
# graph it is the correlation between the value at the start and at the end of
# each DA link: +1 = like links with like (e.g. rich-rich, poor-poor),
# 0 = no pattern, -1 = links join unlike DAs. Only served DAs with a known value
# are used. The p-value shuffles the values among those DAs n_perm times and
# counts how often a shuffle is at least as far from 0 as the real value.
n_perm <- 2000
assortativity_test <- function(g, attribute, city, day) {
  x <- vertex_attr(g, attribute)
  keep <- V(g)$n_stops > 0 & !is.na(x)
  gs <- induced_subgraph(g, which(keep))
  x <- x[keep]
  r <- assortativity(gs, x, directed = TRUE)
  set.seed(421)
  null <- replicate(n_perm, assortativity(gs, sample(x), directed = TRUE))
  data.frame(
    city, day_type = day, attribute,
    das_used = vcount(gs),
    links_used = ecount(gs),
    assortativity = round(r, 4),
    null_mean = round(mean(null), 4),
    p_value = round((sum(abs(null) >= abs(r)) + 1) / (n_perm + 1), 4),
    stringsAsFactors = FALSE
  )
}

# The same measure on the border graph (geography only, no buses), using the same
# DAs. Nearby DAs tend to have similar incomes, so this is the level we would
# expect if buses simply linked each DA to its neighbours. Transit assortativity
# well above it means the bus links like with like more than geography does.
border_assortativity <- function(border, g, attribute) {
  x <- setNames(vertex_attr(g, attribute), V(g)$name)
  keep <- names(x)[V(g)$n_stops > 0 & !is.na(x)]
  b <- border[border$da_a %in% keep & border$da_b %in% keep, ]
  gb <- graph_from_data_frame(b[c("da_a", "da_b")], directed = FALSE,
                              vertices = data.frame(name = keep))
  round(assortativity(gb, x[V(gb)$name], directed = FALSE), 4)
}

# Pairs of DAs that share a border line ("rook" neighbours), i < j.
border_pairs <- function(das) {
  touch <- st_relate(das, das, pattern = "F***1****")
  pairs <- do.call(rbind, lapply(seq_along(touch), function(i) {
    j <- touch[[i]]
    j <- j[j > i]
    if (length(j)) data.frame(i = i, j = j) else NULL
  }))
  data.frame(da_a = das$dauid[pairs$i], da_b = das$dauid[pairs$j], stringsAsFactors = FALSE)
}

# ---- run -------------------------------------------------------------------
all_nodes <- list(); all_edges <- list(); all_summary <- list()
all_border <- list(); all_border_summary <- list(); plot_edges <- list(); plot_das <- list()
all_assort <- list()

for (city in cfg$cities) {
  keep <- system_stop_ids(city)
  das <- system_das(city, keep)
  border <- border_pairs(das)
  border$city <- city
  pts <- st_coordinates(st_point_on_surface(st_geometry(das)))
  rownames(pts) <- das$dauid
  plot_das[[city]] <- cbind(das["dauid"], city = city)

  for (day in cfg$days) {
    built <- build_da_graph(city, day, keep, das)
    g <- built$graph

    m <- da_metrics(g)
    v <- as_data_frame(g, what = "vertices")
    all_nodes[[length(all_nodes) + 1]] <- cbind(city = city, day_type = day,
      v[, c(census_cols, "n_stops", "internal_trips_per_hour")], m, row.names = NULL)[,
      c("city", "day_type", "dauid", census_cols, "n_stops", "internal_trips_per_hour",
        setdiff(names(m), "dauid"))]

    ed <- as_data_frame(g, what = "edges")
    all_edges[[length(all_edges) + 1]] <- cbind(city = city, day_type = day, ed)
    all_summary[[length(all_summary) + 1]] <- da_summary(g, city, day)
    for (a in c("median_household_income_2020", "population_density_km2")) {
      res <- assortativity_test(g, a, city, day)
      res$border_assortativity <- border_assortativity(border, g, a)
      all_assort[[length(all_assort) + 1]] <- res
    }

    # Does the bus link each pair of bordering DAs (either direction)?
    linked <- paste(ed$from, ed$to)
    served <- setNames(V(g)$n_stops > 0, V(g)$name)
    col <- paste0(day, "_linked")
    border[[col]] <- paste(border$da_a, border$da_b) %in% linked |
                     paste(border$da_b, border$da_a) %in% linked
    border[[paste0(day, "_both_served")]] <- served[border$da_a] & served[border$da_b]

    both <- border[[paste0(day, "_both_served")]]
    all_border_summary[[length(all_border_summary) + 1]] <- data.frame(
      city, day_type = day,
      border_pairs = nrow(border),
      linked_pairs = sum(border[[col]]),
      linked_share = round(mean(border[[col]]), 4),
      both_served_pairs = sum(both),
      both_served_but_not_linked = sum(both & !border[[col]]),
      linked_share_of_both_served = round(sum(both & border[[col]]) / sum(both), 4),
      # DA links that jump past the bordering DAs (the bus skips a neighbour)
      da_links_between_non_neighbours = sum(!(linked %in% c(paste(border$da_a, border$da_b),
                                                            paste(border$da_b, border$da_a)))),
      stringsAsFactors = FALSE
    )

    if (nrow(ed)) {
      plot_edges[[length(plot_edges) + 1]] <- data.frame(
        city = city, day_type = day,
        x = pts[ed$from, 1], y = pts[ed$from, 2], xend = pts[ed$to, 1], yend = pts[ed$to, 2],
        trips_per_hour = ed$trips_per_hour)
    }
  }
  all_border[[city]] <- border[, c("city", "da_a", "da_b", "weekday_linked", "weekday_both_served",
                                   "sunday_linked", "sunday_both_served")]
}

nodes_out <- do.call(rbind, all_nodes)
summary_out <- do.call(rbind, all_summary)
border_summary_out <- do.call(rbind, all_border_summary)
save_table(nodes_out, out_dir, "da_nodes.csv")
save_table(do.call(rbind, all_edges), out_dir, "da_edges.csv")
save_table(do.call(rbind, all_border), out_dir, "da_border_links.csv")
save_table(summary_out, out_dir, "da_network_summary.csv")
save_table(border_summary_out, out_dir, "da_border_summary.csv")
assort_out <- do.call(rbind, all_assort)
save_table(assort_out, out_dir, "da_assortativity.csv")
write_session_info(file.path(out_dir, "session_info.txt"), c("igraph", "sf", "ggplot2"))

# ---- figures ---------------------------------------------------------------
# One map per city: DA outlines, served DAs shaded, DA links drawn between DA
# centres with line width by trips per hour. Weekday and Sunday side by side.
edges_plot <- do.call(rbind, plot_edges)
day_labels <- c(weekday = "Weekday (Tue 2026-11-17)", sunday = "Sunday (2026-11-15)")
for (city in cfg$cities) {
  das <- plot_das[[city]]
  served <- nodes_out[nodes_out$city == city, c("day_type", "dauid", "served")]
  shapes <- do.call(rbind, lapply(cfg$days, function(d) {
    s <- das
    s$day_type <- d
    s$served <- served$served[served$day_type == d][match(s$dauid, served$dauid[served$day_type == d])]
    s
  }))
  shapes$day_type <- factor(day_labels[shapes$day_type], levels = day_labels)
  ep <- edges_plot[edges_plot$city == city, ]
  ep$day_type <- factor(day_labels[ep$day_type], levels = day_labels)
  # zoom to the DAs with a stop (large rural DAs would otherwise fill the frame)
  box <- st_bbox(shapes[shapes$served %in% TRUE, ])
  pad <- 1500
  p <- ggplot() +
    geom_sf(data = shapes, aes(fill = served), colour = "grey75", linewidth = 0.15) +
    scale_fill_manual(values = c(`TRUE` = "#dbe8f5", `FALSE` = "grey96"),
                      labels = c(`TRUE` = "Has a stop", `FALSE` = "No stop"), name = "DA") +
    geom_segment(data = ep, aes(x = x, y = y, xend = xend, yend = yend, linewidth = trips_per_hour),
                 colour = "#1f5a96", alpha = 0.7, lineend = "round") +
    scale_linewidth_continuous(range = c(0.15, 1.8), name = "Trips per hour") +
    facet_wrap(~day_type) +
    coord_sf(crs = st_crs(crs_m), datum = NA, expand = FALSE,
             xlim = c(box[["xmin"]] - pad, box[["xmax"]] + pad),
             ylim = c(box[["ymin"]] - pad, box[["ymax"]] + pad)) +
    labs(title = paste(title_city(city), "transit DA network"),
         subtitle = "Nodes are Census DAs; a line joins two DAs linked directly by a bus (or an exchange walk)",
         x = NULL, y = NULL) +
    theme_minimal(base_size = 10) +
    theme(legend.position = "right", panel.grid = element_blank())
  ggsave(file.path(fig_dir, paste0(city, "_da_network.png")), p, width = 11, height = 6, dpi = 200, bg = "white")
}

cat("\nDA networks written to", out_dir, "\n\n")
print(summary_out, row.names = FALSE)
cat("\n")
print(border_summary_out, row.names = FALSE)
cat("\n")
print(assort_out, row.names = FALSE)
