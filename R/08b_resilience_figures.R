# 08b_resilience_figures.R
# Kaedyn: figures for the centrality / vulnerability / Sunday-resilience report.
# Run from the project root after 06, 07 and 07b: Rscript R/08b_resilience_figures.R
# Reads the saved tables only, so figures can be redrawn without re-running 06.
#
# Output (figures/resilience/):
#   attack_curves.png      connectivity kept as stops are removed (RQ1)
#   critical_stops.png     single-stop disruption damage mapped (RQ1)
#   sunday_retention.png   what each system keeps on Sunday (RQ3/RQ4)

if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
source("R/lib/network_resilience.R")
cfg <- resilience_config
fig_dir <- "figures/resilience"
dir.create(fig_dir, recursive = TRUE, showWarnings = FALSE)

# Palette: validated categorical slots 1-3, an ordinal blue ramp, neutral chrome.
ink <- "#191919"; ink2 <- "#666666"; grid_col <- "#e7e7e7"; axis_col <- "#c2c2c2"
slot <- c("#257de0", "#f47230", "#00b894")
city_col <- setNames(slot, cfg$cities)
context <- "#8a8a8a"
ramp <- c("#84b9f3", "#338ced", "#1b64be", "#0e3d7e")
pct <- function(x) paste0(round(100 * x), "%")

hairline_grid <- function(y_at, xlim) {
  abline(h = y_at, col = grid_col, lwd = 1)
  segments(xlim[1], 0, xlim[2], 0, col = axis_col, lwd = 1)
}

# ---- 1. Attack curves --------------------------------------------------------
curves <- read.csv("data/processed/vulnerability/removal_curves.csv", stringsAsFactors = FALSE)
curves <- curves[curves$variant == "exchange", ]
strategies <- c(adaptive_betweenness = "Highest betweenness first (recomputed)",
                strength = "Busiest stops first (frequency)",
                random = "Random stops (mean, 5-95% range)")
strategy_col <- c(adaptive_betweenness = slot[1], strength = slot[2], random = context)

png(file.path(fig_dir, "attack_curves.png"), width = 2400, height = 1500, res = 200)
par(mfrow = c(2, 3), mar = c(3.4, 4.4, 2.4, 1.2), oma = c(0.6, 1.2, 5.2, 0), las = 1,
    family = "sans", col.axis = ink2, fg = axis_col, mgp = c(2.3, 0.6, 0), tcl = -0.25)
for (day in cfg$days) {
  for (city in cfg$cities) {
    d <- curves[curves$city == city & curves$day_type == day, ]
    xlim <- c(0, 10)
    plot(NA, xlim = xlim, ylim = c(0, 100), axes = FALSE, xlab = "", ylab = "", xaxs = "i", yaxs = "i")
    hairline_grid(c(25, 50, 75, 100), xlim)
    axis(1, at = c(0, 2, 4, 6, 8, 10), labels = paste0(c(0, 2, 4, 6, 8, 10), "%"), lwd = 0, lwd.ticks = 1,
         col.ticks = axis_col, cex.axis = 0.9)
    axis(2, at = c(0, 25, 50, 75, 100), labels = paste0(c(0, 25, 50, 75, 100), "%"), lwd = 0,
         cex.axis = 0.9)
    r <- d[d$strategy == "random", ]
    r <- r[order(r$k), ]
    x <- c(0, 100 * r$share_removed)
    polygon(c(x, rev(x)), c(100, 100 * r$connected_pair_retention_p95, rev(c(100, 100 * r$connected_pair_retention_p05))),
            col = adjustcolor(context, 0.18), border = NA)
    lines(x, c(100, 100 * r$connected_pair_retention), col = context, lwd = 2, lend = 1, ljoin = 1)
    for (s in c("strength", "adaptive_betweenness")) {
      t <- d[d$strategy == s, ]
      t <- t[order(t$k), ]
      lines(100 * t$share_removed, 100 * t$connected_pair_retention, col = strategy_col[[s]], lwd = 2,
            lend = 1, ljoin = 1)
    }
    day_label <- if (day == "sunday") "Sunday" else "weekday"
    title(main = sprintf("%s, %s (%d stops)", title_city(city), day_label, d$n_stops[1]),
          adj = 0, font.main = 2, cex.main = 1.05, col.main = ink, line = 0.7)
    if (city == "kelowna") mtext("Connected stop pairs kept", side = 2, line = 3.1, las = 0, cex = 0.75, col = ink2)
    if (day == "sunday") mtext("Share of stops removed", side = 1, line = 2.2, cex = 0.75, col = ink2)
  }
}
mtext("Removing a few central stops disconnects far more of the network than losing stops at random",
      outer = TRUE, side = 3, line = 3.4, at = 0.008, adj = 0, cex = 1.15, font = 2, col = ink)
mtext("Exchange-linked network. Connectivity is measured among the stops that remain, relative to the intact network.",
      outer = TRUE, side = 3, line = 2.2, at = 0.008, adj = 0, cex = 0.8, col = ink2)
par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0), new = TRUE)
plot(NA, xlim = c(0, 1), ylim = c(0, 1), axes = FALSE, xlab = "", ylab = "")
legend(0.005, 0.955, legend = strategies, col = strategy_col[names(strategies)], lwd = c(2, 2, 2),
       horiz = TRUE, bty = "n", cex = 0.85, text.col = ink, seg.len = 1.6, x.intersp = 0.5, xjust = 0)
invisible(dev.off())

# ---- 2. Critical stops map ---------------------------------------------------
single <- read.csv("data/processed/vulnerability/single_stop_removal.csv", stringsAsFactors = FALSE,
                   colClasses = c(stop_id = "character"))
single <- single[single$day_type == "weekday" & single$variant == "exchange", ]
bins <- c(-Inf, 0, 0.01, 0.05, 0.20, Inf)
bin_labels <- c("No pair disconnected", "Up to 1% of pairs", "1-5%", "5-20%", "More than 20%")
bin_col <- c("#c2c2c2", ramp)
bin_cex <- c(0.35, 0.5, 0.7, 1.05, 1.5)

png(file.path(fig_dir, "critical_stops.png"), width = 2700, height = 1350, res = 200)
par(mfrow = c(1, 3), mar = c(0.6, 0.6, 2.6, 0.6), oma = c(3.2, 0, 4.4, 0), family = "sans")
for (city in cfg$cities) {
  s <- single[single$city == city, ]
  net <- read_stop_network(city, "weekday")
  nodes <- net$nodes[match(s$stop_id, net$nodes$stop_id), ]
  edges <- net$edges[net$edges$from %in% s$stop_id & net$edges$to %in% s$stop_id, ]
  lat0 <- mean(range(nodes$lat)); lon0 <- mean(range(nodes$lon))
  km_x <- function(lon) (lon - lon0) * cos(lat0 * pi / 180) * 111.195
  km_y <- function(lat) (lat - lat0) * 111.195
  x <- km_x(nodes$lon); y <- km_y(nodes$lat)
  plot(x, y, type = "n", asp = 1, axes = FALSE, xlab = "", ylab = "")
  from <- match(edges$from, s$stop_id); to <- match(edges$to, s$stop_id)
  segments(x[from], y[from], x[to], y[to], col = "#d9d9d9", lwd = 0.8)
  bin <- cut(s$disconnected_share, bins, labels = FALSE)
  o <- order(bin)
  points(x[o], y[o], pch = 21, bg = bin_col[bin[o]], col = "white", lwd = 0.6, cex = bin_cex[bin[o]])
  # Number the three most damaging places (at most one per 1 km, so one corridor is
  # not numbered three times) and name them in a key; names beside nearby points collide.
  labelled <- integer(0)
  for (i in order(-s$disconnected_share, -s$efficiency_loss)) {
    if (length(labelled) == 3) break
    if (length(labelled) && min(sqrt((x[labelled] - x[i])^2 + (y[labelled] - y[i])^2)) < 1) next
    labelled <- c(labelled, i)
  }
  # White halo first so the numbers stay legible over dense stops.
  number_pos <- c(4, 2, 1)[seq_along(labelled)]
  nudge <- 0.012 * diff(par("usr")[1:2])
  for (a in seq(0, 2 * pi, length.out = 13)[-13]) {
    text(x[labelled] + nudge * 0.25 * cos(a), y[labelled] + nudge * 0.25 * sin(a), seq_along(labelled),
         pos = number_pos, offset = 0.55, cex = 0.85, font = 2, col = "white")
  }
  text(x[labelled], y[labelled], seq_along(labelled), pos = number_pos, offset = 0.55, cex = 0.85,
       font = 2, col = ink)
  legend("topleft", legend = sprintf("%d  %s  (%s)", seq_along(labelled), s$stop_name[labelled],
                                     pct(s$disconnected_share[labelled])),
         bty = "n", cex = 0.78, text.col = ink, inset = c(0.01, 0.01))
  usr <- par("usr")
  bar_x <- usr[1] + 0.06 * diff(usr[1:2]); bar_y <- usr[3] + 0.05 * diff(usr[3:4])
  segments(bar_x, bar_y, bar_x + 5, bar_y, col = ink2, lwd = 1.5)
  text(bar_x + 2.5, bar_y, "5 km", pos = 3, cex = 0.7, col = ink2, offset = 0.3)
  title(main = sprintf("%s (%d stops)", title_city(city), nrow(s)), adj = 0, font.main = 2,
        cex.main = 1.15, col.main = ink, line = 0.6)
}
mtext("Where a single stop closure does the most damage (weekday, exchange-linked network)",
      outer = TRUE, side = 3, line = 2.6, at = 0.008, adj = 0, cex = 1.15, font = 2, col = ink)
mtext("Colour = share of the other stop pairs that lose every directed path when the stop is removed.",
      outer = TRUE, side = 3, line = 1.4, at = 0.008, adj = 0, cex = 0.8, col = ink2)
par(fig = c(0, 1, 0, 1), oma = c(0, 0, 0, 0), mar = c(0, 0, 0, 0), new = TRUE)
plot(NA, xlim = c(0, 1), ylim = c(0, 1), axes = FALSE, xlab = "", ylab = "")
legend(0.5, 0.02, legend = bin_labels, pch = 21, pt.bg = bin_col, col = "white", pt.lwd = 0.6,
       pt.cex = c(1.2, 1.35, 1.55, 1.8, 2.1), horiz = TRUE, bty = "n", cex = 0.85, text.col = ink,
       xjust = 0.5, yjust = 0, x.intersp = 0.9, text.width = NA)
invisible(dev.off())

# ---- 3. Sunday retention dot plot --------------------------------------------
ret <- read.csv("data/processed/sunday/sunday_retention.csv", stringsAsFactors = FALSE)
acc <- read.csv("data/processed/sunday/accessibility_retention.csv", stringsAsFactors = FALSE)
get <- function(tbl, column, ...) {
  f <- list(...)
  vapply(cfg$cities, function(city) {
    keep <- tbl$city == city
    for (n in names(f)) keep <- keep & tbl[[n]] == f[[n]]
    tbl[[column]][keep]
  }, numeric(1))
}
rows <- list(
  "Scheduled trips" = get(ret, "trip_retention", variant = "exchange"),
  "Average hourly frequency" = get(ret, "frequency_retention", variant = "exchange"),
  "Stops served" = get(ret, "stop_retention", variant = "exchange"),
  "Connected stop pairs (exchange-linked)" = get(ret, "pair_retention", variant = "exchange"),
  "Connected stop pairs (service network, as built)" = get(ret, "pair_retention", variant = "service"),
  "Travel-time efficiency (exchange-linked)" = get(ret, "efficiency_retention", variant = "exchange"),
  "Neighbourhood access (exchange-linked, weekday base)" = get(acc, "population_weighted_retention", variant = "exchange_fixed"),
  "Neighbourhood access (03 as published)" = get(acc, "population_weighted_retention", variant = "published"))

png(file.path(fig_dir, "sunday_retention.png"), width = 2000, height = 1200, res = 200)
par(mar = c(3.2, 19.5, 2.2, 1.5), oma = c(0, 0, 3.2, 0), family = "sans", las = 1, col.axis = ink2,
    fg = axis_col, mgp = c(2, 0.6, 0), tcl = -0.25)
n_rows <- length(rows)
yy <- rev(seq_len(n_rows))
plot(NA, xlim = c(0, 1), ylim = c(0.5, n_rows + 0.5), axes = FALSE, xlab = "", ylab = "", xaxs = "i")
abline(v = seq(0, 1, 0.25), col = grid_col, lwd = 1)
axis(1, at = seq(0, 1, 0.25), labels = pct(seq(0, 1, 0.25)), lwd = 0, lwd.ticks = 1, col.ticks = axis_col,
     cex.axis = 0.85)
axis(2, at = yy, labels = names(rows), lwd = 0, cex.axis = 0.85, col.axis = ink)
for (i in seq_len(n_rows)) {
  v <- rows[[i]]
  segments(min(v), yy[i], max(v), yy[i], col = "#d9d9d9", lwd = 2)
  points(v, rep(yy[i], 3), pch = 21, bg = city_col, col = "white", lwd = 2, cex = 1.7)
}
mtext("Share of the weekday kept on Sunday", side = 1, line = 2.1, cex = 0.8, col = ink2)
mtext("What each system keeps on Sunday", outer = TRUE, side = 3, line = 2, at = 0.012, adj = 0,
      cex = 1.15, font = 2, col = ink)
mtext("Sunday 2026-11-15 vs Tuesday 2026-11-17. Vernon excludes the separate Shuswap system except in the published row.",
      outer = TRUE, side = 3, line = 0.8, at = 0.012, adj = 0, cex = 0.75, col = ink2)
legend(0, n_rows + 0.75, legend = title_city(cfg$cities), pch = 21, pt.bg = city_col, col = "white",
       pt.cex = 1.6, horiz = TRUE, bty = "n", cex = 0.85, text.col = ink, xpd = TRUE, yjust = 0)
invisible(dev.off())
cat("Figures saved to", fig_dir, "\n")
