# 02_plot_networks.R   (base R graphics + igraph only)
# Draws the weekday and Sunday stop networks for each city, so we can check that the
# networks built by 01 and 01b look right. Every stop sits at its real coordinates and,
# when available, the lines follow the real bus routes from shapes.txt.
#
# This script only SHOWS the networks. Analysis (centrality, connectivity, Sunday
# resilience, accessibility) is done in the other team members' scripts.
#
# Run order: 01 -> 01b -> 02
#
# Input:
#   data/processed/merged/<city>_<daytype>_edges.csv / _nodes.csv   (from script 01b)
#   data/processed/clean/<city>_<daytype>_shapes.csv                (from script 01; optional)
# Output (in figures/):
#   <city>_networks.png   weekday | Sunday network drawn at real stop locations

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
in_dir     <- "data/processed/merged"   # use "data/processed/clean" to plot the unmerged networks
shapes_dir <- "data/processed/clean"    # where script 01 saved the route paths
out_dir    <- "figures"
cities     <- c("kelowna", "kamloops", "vernon")
day_types  <- c("weekday", "sunday")

use_route_shapes <- TRUE   # TRUE = draw lines along the real routes; FALSE = straight lines between stops

col_stop  <- "#2C7FB8"
col_route <- "#4D4D4D"

dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
label_city <- function(x) paste0(toupper(substr(x, 1, 1)), substr(x, 2, nchar(x)))

# ---- helpers --------------------------------------------------------------
load_net <- function(city, day) {
  p <- file.path(in_dir, paste0(city, "_", day))
  list(
    edges = read.csv(paste0(p, "_edges.csv"), stringsAsFactors = FALSE,
                     colClasses = c(from = "character", to = "character")),
    nodes = read.csv(paste0(p, "_nodes.csv"), stringsAsFactors = FALSE,
                     colClasses = c(stop_id = "character"))
  )
}

load_shapes <- function(city, day) {
  f <- file.path(shapes_dir, paste0(city, "_", day, "_shapes.csv"))
  if (!use_route_shapes || !file.exists(f)) return(NULL)
  read.csv(f, stringsAsFactors = FALSE, colClasses = c(shape_id = "character"))
}

# one shared frame per city so weekday and Sunday panels line up exactly
make_frame <- function(lat, lon) {
  lat0 <- mean(range(lat, na.rm = TRUE)); lon0 <- mean(range(lon, na.rm = TRUE))
  x <- (lon - lon0) * cos(lat0 * pi / 180)
  y <- lat - lat0
  list(lat0 = lat0, lon0 = lon0, s = max(abs(c(x, y)), na.rm = TRUE) * 1.05)
}
project <- function(lat, lon, f) {
  cbind((lon - f$lon0) * cos(f$lat0 * pi / 180) / f$s, (lat - f$lat0) / f$s)
}

draw_shapes <- function(shp, frame, col, lwd) {
  for (sh in split(shp, shp$shape_id)) {
    xy <- project(sh$lat, sh$lon, frame)
    lines(xy[, 1], xy[, 2], col = col, lwd = lwd, lend = 1)
  }
}

draw_panel <- function(net, frame, title_txt, shapes = NULL) {
  s  <- net$nodes
  xy <- project(s$lat, s$lon, frame)
  g  <- graph_from_data_frame(net$edges, directed = TRUE,
                              vertices = data.frame(name = s$stop_id, stringsAsFactors = FALSE))

  # empty map area first, then the real route paths, then the stops on top
  plot(NA, xlim = c(-1, 1), ylim = c(-1, 1), asp = 1, axes = FALSE, xlab = "", ylab = "")
  if (!is.null(shapes)) draw_shapes(shapes, frame, adjustcolor(col_route, 0.40), 1.5)

  plot(g, add = TRUE, layout = xy, rescale = FALSE,
       vertex.size        = 1.6,
       vertex.color       = col_stop,
       vertex.frame.color = NA,
       vertex.label       = NA,
       edge.arrow.mode    = 0,
       edge.width         = 0.3 + 0.5 * sqrt(net$edges$trips_per_hour),
       edge.color         = if (is.null(shapes)) adjustcolor("grey30", 0.45) else NA)

  title(main = title_txt, cex.main = 1.3, line = 0.6)

  line_label <- if (is.null(shapes)) "Link between consecutive stops" else "Bus route (real path)"
  legend("bottomleft", legend = c("Bus stop", line_label),
         col = c(col_stop, adjustcolor(col_route, 0.6)), pch = c(19, NA), lty = c(0, 1),
         lwd = 1.5, bty = "n", cex = 0.9, pt.cex = 1.3)
}

# ---- draw: weekday | Sunday, per city -------------------------------------
for (city in cities) {
  tryCatch({
    wk  <- load_net(city, "weekday");  sun <- load_net(city, "sunday")
    wk_shp  <- load_shapes(city, "weekday")
    sun_shp <- load_shapes(city, "sunday")
    if (is.null(wk_shp) || is.null(sun_shp)) {
      wk_shp <- NULL; sun_shp <- NULL
      message(city, ": no shapes file found, drawing straight lines between stops")
    }

    frame <- make_frame(c(wk$nodes$lat, sun$nodes$lat, wk_shp$lat, sun_shp$lat),
                        c(wk$nodes$lon, sun$nodes$lon, wk_shp$lon, sun_shp$lon))

    png(file.path(out_dir, paste0(city, "_networks.png")),
        width = 2600, height = 1400, res = 150)
    par(mfrow = c(1, 2), mar = c(0.5, 0.5, 3, 0.5))
    draw_panel(wk, frame, sprintf("%s: weekday  (%d stops, %d links)",
                                  label_city(city), nrow(wk$nodes), nrow(wk$edges)),
               shapes = wk_shp)
    draw_panel(sun, frame, sprintf("%s: Sunday  (%d stops, %d links)",
                                   label_city(city), nrow(sun$nodes), nrow(sun$edges)),
               shapes = sun_shp)
    dev.off()
  }, error = function(e) {
    if (dev.cur() > 1) dev.off()
    message("SKIPPED ", city, ": ", conditionMessage(e))
  })
}

cat("Plots written to", normalizePath(out_dir), "\n")
print(list.files(out_dir, pattern = "_networks\\.png$"))
