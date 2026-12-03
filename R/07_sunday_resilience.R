# 07_sunday_resilience.R
# Kaedyn: how the switch from weekday to Sunday service changes network structure
# and resilience (RQ3, network side). Sunday is treated as a stress test applied
# to the weekday network.
# Run from the project root after 05: Rscript R/07_sunday_resilience.R
#
# Every Sunday stop is also a weekday stop, so both days are measured on the
# weekday stop set and a stop without Sunday service counts as unreachable.
#   1. Retention: routes, trips and frequency (service), stops and links
#      (coverage), reachable stop pairs and travel-time efficiency (connectivity),
#      and longer Sunday paths between stops that stay connected (detours).
#   2. Decomposition: weekday -> weekday minus the stops Sunday does not serve
#      (stop loss only) -> the actual Sunday network (stop loss + link changes).
#   3. Null model: does the Sunday stop loss disconnect the remaining stops more or
#      less than removing the same number of random or highest-betweenness stops?
#   4. Hub stability: betweenness rank stability, top-stop overlap, concentration.
#   5. Stop level: which stops lose Sunday service, frequency or reach, and how the
#      dropped stops compare with retained stops on weekday centrality.
# Trip and route counts come from the raw GTFS for each city's own system (Vernon
# excludes Shuswap); full-feed counts are checked against the baseline.
#
# Output (data/processed/sunday/):
#   sunday_retention.csv         one row per city/variant
#   sunday_decomposition.csv     weekday / stop loss only / Sunday
#   sunday_null_model.csv        actual vs random vs targeted stop loss
#   hub_stability.csv            weekday vs Sunday hubs
#   sunday_stop_changes.csv      one row per weekday stop and variant
#   dropped_vs_retained.csv      weekday centrality of dropped vs retained stops
#   retention_by_centrality.csv  Sunday stop retention by weekday betweenness group

if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
suppressPackageStartupMessages(library(igraph))
source("R/lib/network_resilience.R")
source("R/lib/gtfs_helpers.R")
cfg <- resilience_config
out_dir <- "data/processed/sunday"
construction <- read.csv("data/processed/clean/network_summary.csv", stringsAsFactors = FALSE)
baseline <- read.csv("data/processed/baseline/network_metrics.csv", stringsAsFactors = FALSE)
city_folder <- c(kelowna = "^kelowna", kamloops = "^kamloop", vernon = "^vernon")

gtfs_file <- function(dir, name) {
  path <- file.path(dir, paste0(name, ".txt"))
  if (!file.exists(path)) return(NULL)
  read.csv(path, colClasses = "character", stringsAsFactors = FALSE, check.names = FALSE,
           fileEncoding = "UTF-8-BOM")
}

# Scheduled trips and routes on a date, counted as in 01 (a trip needs at least one
# link between two different stops), for the full feed and for the city's system.
service_counts <- function(city, date, keep) {
  dirs <- list.dirs("data/raw", recursive = FALSE)
  dir <- dirs[grepl(city_folder[[city]], basename(dirs), ignore.case = TRUE)][1]
  trips <- gtfs_file(dir, "trips")
  st <- gtfs_file(dir, "stop_times")
  svc <- active_services(gtfs_file(dir, "calendar"), gtfs_file(dir, "calendar_dates"), as.Date(date))
  trips <- trips[trips$service_id %in% svc, ]
  st <- st[st$trip_id %in% trips$trip_id, ]
  st <- st[order(st$trip_id, as.numeric(st$stop_sequence)), ]
  n <- nrow(st)
  linked <- unique(st$trip_id[which(st$trip_id[-n] == st$trip_id[-1] & st$stop_id[-n] != st$stop_id[-1])])
  map <- read.csv(file.path("data/processed/merged", paste0(city, "_stop_merge_map.csv")),
                  colClasses = "character")
  node <- map$new_id[match(st$stop_id, map$stop_id)]
  stopifnot(!anyNA(node))
  all_in <- tapply(node %in% keep, st$trip_id, all)
  any_in <- tapply(node %in% keep, st$trip_id, any)
  if (any(all_in != any_in)) stop("A trip crosses the transit-system boundary: ", city)
  inside <- linked[all_in[linked]]
  route <- function(ids) trips$route_id[match(ids, trips$trip_id)]
  data.frame(feed_trips = length(linked), feed_routes = length(unique(route(linked))),
             system_trips = length(inside), system_routes = length(unique(route(inside))))
}

retention_rows <- decomposition_rows <- null_rows <- hub_rows <- change_rows <- dropped_rows <- group_rows <- list()
for (city in cfg$cities) {
  keep <- system_stop_ids(city)
  wk_net <- restrict_network(read_stop_network(city, "weekday"), keep)
  su_net <- restrict_network(read_stop_network(city, "sunday"), keep)
  U <- wk_net$nodes$stop_id
  R <- su_net$nodes$stop_id
  D <- setdiff(U, R)
  if (!all(R %in% U)) stop("Sunday serves a stop that the weekday does not: ", city)
  iR <- match(R, U)

  dates <- setNames(construction$date[construction$city == city], construction$day_type[construction$city == city])
  counts <- lapply(cfg$days, function(day) service_counts(city, dates[[day]], keep))
  names(counts) <- cfg$days
  for (day in cfg$days) {
    b <- baseline[baseline$city == city & baseline$day_type == day, ]
    if (counts[[day]]$feed_trips != b$n_scheduled_trips || counts[[day]]$feed_routes != b$n_scheduled_routes) {
      stop("Trip/route counts differ from the baseline: ", city, " ", day)
    }
  }
  span <- setNames(baseline$operating_span_hours[baseline$city == city], baseline$day_type[baseline$city == city])
  wk_keys <- paste(wk_net$edges$from, wk_net$edges$to)
  su_keys <- paste(su_net$edges$from, su_net$edges$to)
  wk_links <- exchange_links(wk_net$nodes)
  su_links <- exchange_links(su_net$nodes)

  for (variant in cfg$variants) {
    label <- data.frame(city, variant)
    W <- stop_graph(wk_net, variant, wk_links)
    S <- stop_graph(su_net, variant, su_links)
    stopifnot(identical(V(W)$name, U), identical(V(S)$name, R))
    dW <- travel_times(W)
    dS <- travel_times(S)
    refW <- intact_reference(W, dW)
    dWR <- dW[iR, iR, drop = FALSE]
    reach_W <- sum(is.finite(dW)); eff_W <- sum(1 / dW)
    reach_WR <- sum(is.finite(dWR)); eff_WR <- sum(1 / dWR)
    reach_S <- sum(is.finite(dS)); eff_S <- sum(1 / dS)
    stop_loss <- removal_damage(W, D, refW)
    stopifnot(stop_loss$pairs_before == reach_WR)
    reach_B <- reach_WR - stop_loss$pairs_disconnected
    eff_B <- stop_loss$efficiency_retention * eff_WR
    both <- is.finite(dWR) & is.finite(dS)
    slower <- dS[both] / dWR[both]
    nW <- length(U); nS <- length(R)

    # 1. Retention ------------------------------------------------------------
    retention_rows[[paste(city, variant)]] <- cbind(label,
      weekday_routes = counts$weekday$system_routes, sunday_routes = counts$sunday$system_routes,
      route_retention = counts$sunday$system_routes / counts$weekday$system_routes,
      weekday_trips = counts$weekday$system_trips, sunday_trips = counts$sunday$system_trips,
      trip_retention = counts$sunday$system_trips / counts$weekday$system_trips,
      weekday_span_hours = span[["weekday"]], sunday_span_hours = span[["sunday"]],
      weekday_frequency = sum(wk_net$edges$trips_per_hour), sunday_frequency = sum(su_net$edges$trips_per_hour),
      frequency_retention = sum(su_net$edges$trips_per_hour) / sum(wk_net$edges$trips_per_hour),
      trip_segment_retention = sum(su_net$edges$n_trips) / sum(wk_net$edges$n_trips),
      weekday_stops = nW, sunday_stops = nS, stop_retention = nS / nW,
      weekday_links = length(wk_keys), sunday_links = length(su_keys),
      link_retention = mean(wk_keys %in% su_keys), sunday_only_links = sum(!su_keys %in% wk_keys),
      weekday_reachable_share = reach_W / (nW * (nW - 1)),
      sunday_reachable_share = reach_S / (nS * (nS - 1)),
      pair_retention = reach_S / reach_W,
      pair_retention_retained_stops = reach_S / reach_WR,
      efficiency_retention = eff_S / eff_W,
      efficiency_retention_retained_stops = eff_S / eff_WR,
      pairs_connected_both_days = sum(both),
      median_travel_time_ratio = median(slower),
      share_pairs_25pct_slower = mean(slower > 1.25),
      pairs_connected_only_sunday = sum(!is.finite(dWR) & is.finite(dS)))

    # 2. Decomposition --------------------------------------------------------
    decomposition_rows[[paste(city, variant)]] <- cbind(label,
      stage = c("weekday", "stop_loss_only", "sunday"),
      stops = c(nW, nS, nS),
      reachable_pairs = c(reach_W, reach_B, reach_S),
      share_of_weekday_pairs = c(reach_W, reach_B, reach_S) / reach_W,
      share_of_weekday_efficiency = c(eff_W, eff_B, eff_S) / eff_W,
      retained_stop_pair_retention = c(1, reach_B, reach_S) / c(1, reach_WR, reach_WR),
      retained_stop_efficiency_retention = c(1, eff_B, eff_S) / c(1, eff_WR, eff_WR))

    # 3. Null model: the same number of stops removed at random / by betweenness
    cW <- stop_centrality(W)
    cS <- stop_centrality(S)
    set.seed(cfg$seed + 100 + match(city, cfg$cities))   # same random stop sets in both variants
    random <- do.call(rbind, lapply(seq_len(cfg$null_reps), function(i) {
      removal_damage(W, sample(U, length(D)), refW)[c("connected_pair_retention", "efficiency_retention")]
    }))
    targeted <- removal_damage(W, head(static_order(cW, "betweenness"), length(D)), refW)
    null_rows[[paste(city, variant)]] <- cbind(label, stops_removed = length(D),
      share_removed = length(D) / nW, metric = c("connected_pair_retention", "efficiency_retention"),
      sunday_stop_loss = c(stop_loss$connected_pair_retention, stop_loss$efficiency_retention),
      sunday_actual = c(reach_S / reach_WR, eff_S / eff_WR),
      random_mean = colMeans(random),
      random_p05 = apply(random, 2, quantile, 0.05, names = FALSE),
      random_p95 = apply(random, 2, quantile, 0.95, names = FALSE),
      share_random_at_or_below = c(mean(random[, 1] <= stop_loss$connected_pair_retention + 1e-12),
                                   mean(random[, 2] <= stop_loss$efficiency_retention + 1e-12)),
      targeted_betweenness = c(targeted$connected_pair_retention, targeted$efficiency_retention))

    # 4. Hub stability --------------------------------------------------------
    top_w <- head(static_order(cW, "betweenness"), 10)
    top_s <- head(static_order(cS, "betweenness"), 10)
    zW <- centralization_summary(W, cW)
    zS <- centralization_summary(S, cS)
    hub_rows[[paste(city, variant)]] <- cbind(label,
      betweenness_rank_spearman = cor(cW$betweenness[iR], cS$betweenness, method = "spearman"),
      top10_overlap = length(intersect(top_w, top_s)),
      weekday_top10_served_sunday = sum(top_w %in% R),
      weekday_top_stop = wk_net$nodes$stop_name[match(top_w[1], U)],
      sunday_top_stop = su_net$nodes$stop_name[match(top_s[1], R)],
      weekday_max_betweenness = zW$max_betweenness_normalized,
      sunday_max_betweenness = zS$max_betweenness_normalized,
      weekday_betweenness_centralization = zW$betweenness_centralization,
      sunday_betweenness_centralization = zS$betweenness_centralization,
      weekday_top5_betweenness_share = zW$top5_betweenness_share,
      sunday_top5_betweenness_share = zS$top5_betweenness_share,
      weekday_betweenness_gini = zW$betweenness_gini, sunday_betweenness_gini = zS$betweenness_gini,
      weekday_articulation_share = zW$articulation_share, sunday_articulation_share = zS$articulation_share)

    # 5. Stop level -----------------------------------------------------------
    at_sunday <- match(U, R)
    sunday_value <- function(x) ifelse(is.na(at_sunday), 0, x[at_sunday])
    harmonic_W <- rowSums(1 / dW) / (nW - 1)
    harmonic_S <- sunday_value(rowSums(1 / dS) / (nW - 1))   # weekday denominator on both days
    undirected <- as_undirected(W, mode = "collapse", edge.attr.comb = "ignore")
    group <- cut(rank(cW$betweenness, ties.method = "average") / nW,
      c(-Inf, 0.25, 0.75, 0.95, Inf), labels = c("bottom 25%", "middle 50%", "75-95th pct", "top 5%"))
    changes <- cbind(label, stop_id = U, stop_name = wk_net$nodes$stop_name,
      lat = wk_net$nodes$lat, lon = wk_net$nodes$lon, served_sunday = !is.na(at_sunday),
      weekday_strength = cW$total_strength, sunday_strength = sunday_value(cS$total_strength),
      weekday_out_reach = cW$out_reachable, sunday_out_reach = sunday_value(cS$out_reachable),
      weekday_in_reach = cW$in_reachable, sunday_in_reach = sunday_value(cS$in_reachable),
      weekday_harmonic = harmonic_W, sunday_harmonic = harmonic_S,
      weekday_betweenness_normalized = cW$betweenness_normalized,
      sunday_betweenness_normalized = ifelse(is.na(at_sunday), NA_real_, cS$betweenness_normalized[at_sunday]),
      weekday_betweenness_rank = rank(-cW$betweenness, ties.method = "min"),
      sunday_betweenness_rank = ifelse(is.na(at_sunday), NA_real_,
                                       rank(-cS$betweenness, ties.method = "min")[at_sunday]),
      weekday_betweenness_group = as.character(group),
      weekday_articulation_point = cW$articulation_point,
      weekday_coreness = unname(coreness(undirected)))
    changes$strength_retention <- changes$sunday_strength / changes$weekday_strength
    changes$out_reach_retention <- ifelse(changes$weekday_out_reach > 0,
                                          changes$sunday_out_reach / changes$weekday_out_reach, NA_real_)
    changes$harmonic_retention <- ifelse(changes$weekday_harmonic > 0,
                                         changes$sunday_harmonic / changes$weekday_harmonic, NA_real_)
    change_rows[[paste(city, variant)]] <- changes

    dropped <- !changes$served_sunday
    compare <- function(x) {
      p <- if (any(dropped) && any(!dropped)) suppressWarnings(
        wilcox.test(x[dropped], x[!dropped], exact = FALSE)$p.value) else NA_real_
      c(median(x[dropped]), median(x[!dropped]), p)
    }
    b <- compare(changes$weekday_betweenness_normalized)
    s <- compare(changes$weekday_strength)
    h <- compare(changes$weekday_harmonic)
    dropped_rows[[paste(city, variant)]] <- cbind(label, weekday_stops = nW, dropped_stops = sum(dropped),
      dropped_share = mean(dropped),
      dropped_median_betweenness = b[1], retained_median_betweenness = b[2], betweenness_p_value = b[3],
      dropped_median_strength = s[1], retained_median_strength = s[2], strength_p_value = s[3],
      dropped_median_harmonic = h[1], retained_median_harmonic = h[2], harmonic_p_value = h[3],
      dropped_branch_share = mean(changes$weekday_coreness[dropped] < 2),
      retained_branch_share = mean(changes$weekday_coreness[!dropped] < 2),
      dropped_articulation_share = mean(changes$weekday_articulation_point[dropped]),
      retained_articulation_share = mean(changes$weekday_articulation_point[!dropped]),
      retained_median_strength_retention = median(changes$strength_retention[!dropped]),
      retained_median_reach_retention = median(changes$out_reach_retention[!dropped], na.rm = TRUE))
    group_rows[[paste(city, variant)]] <- do.call(rbind, lapply(levels(group), function(grp) {
      x <- changes[changes$weekday_betweenness_group == grp, ]
      cbind(label, weekday_betweenness_group = grp, stops = nrow(x),
            served_sunday_share = mean(x$served_sunday),
            median_strength_retention = median(x$strength_retention),
            median_reach_retention = median(x$out_reach_retention, na.rm = TRUE))
    }))
  }
}

retention_tbl <- do.call(rbind, retention_rows)
save_table(retention_tbl, out_dir, "sunday_retention.csv")
save_table(do.call(rbind, decomposition_rows), out_dir, "sunday_decomposition.csv")
save_table(do.call(rbind, null_rows), out_dir, "sunday_null_model.csv")
save_table(do.call(rbind, hub_rows), out_dir, "hub_stability.csv")
save_table(do.call(rbind, change_rows), out_dir, "sunday_stop_changes.csv")
save_table(do.call(rbind, dropped_rows), out_dir, "dropped_vs_retained.csv")
save_table(do.call(rbind, group_rows), out_dir, "retention_by_centrality.csv")

cat("Sunday resilience results saved to", out_dir, "\n")
print(retention_tbl[c("city", "variant", "trip_retention", "frequency_retention", "stop_retention",
                      "pair_retention", "pair_retention_retained_stops", "efficiency_retention",
                      "median_travel_time_ratio")], row.names = FALSE, digits = 3)
