# RQ2/RQ3/RQ5 helpers. No package installation or upstream data writes.
# Reuse the reviewed shared network helpers; do not restore the older copy when merging.
source("R/lib/network_resilience.R")
source("R/lib/gtfs_helpers.R")
source("R/lib/final_accessibility.R")

equity_config <- list(cities = c("kelowna", "kamloops", "vernon"),
  budget_fraction = 0.10, max_access_m = 800, decay_m = 400, study_buffer_m = 1200)
equity_network_inputs <- c(
  indicators = "data/processed/cross_city/cross_city_indicators.csv",
  retention = "data/processed/sunday/accessibility_retention.csv"
)
equity_assert <- function(ok, message) if (!isTRUE(ok)) stop(message, call. = FALSE)
equity_read <- function(path, ids = character()) {
  read.csv(path, stringsAsFactors = FALSE,
           colClasses = if (length(ids)) setNames(rep("character", length(ids)), ids) else NA)
}
equity_save <- function(x, dir, name) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  write.csv(x, file.path(dir, name), row.names = FALSE, na = "NA")
}
equity_manifest <- function(paths, dir) {
  paths <- sort(unique(paths))
  equity_assert(all(file.exists(paths)), "A manifest input does not exist.")
  equity_save(data.frame(path = paths, bytes = file.info(paths)$size,
    md5 = unname(tools::md5sum(paths))), dir, "input_manifest.csv")
  writeLines(trimws(capture.output(sessionInfo()), which = "right"),
    file.path(dir, "session_info.txt"))
}
equity_input_paths <- function(raw = FALSE) {
  paths <- c("data/processed/census/da_accessibility.csv",
    "data/processed/census/da_accessibility.gpkg", "data/processed/census/stop_to_da.csv",
    "data/processed/accessibility/da_accessibility.csv",
    "data/processed/accessibility/da_accessibility_all_das.csv",
    "data/processed/accessibility/model_definition.csv", "R/lib/final_accessibility.R",
    unname(equity_network_inputs),
    unlist(lapply(equity_config$cities, function(city) {
      file.path("data/processed/merged", paste0(city, "_",
        c("weekday_nodes.csv", "weekday_edges.csv", "sunday_nodes.csv", "sunday_edges.csv")))
    })))
  if (raw) for (city in equity_config$cities) {
    folder <- file.path("data/raw", title_city(city))
    paths <- c(paths, file.path("data/processed/merged", paste0(city, "_stop_merge_map.csv")),
      file.path(folder, c("trips.txt", "stop_times.txt", "routes.txt", "calendar_dates.txt")))
    if (file.exists(file.path(folder, "calendar.txt"))) paths <- c(paths, file.path(folder, "calendar.txt"))
  }
  paths
}

# Frequency is from bus edges only; walks affect directed reachability only.
# A fixed weekday destination base prevents added/lost Sunday stops changing
# the denominator. Inactive weekday stops have no Sunday contribution.
equity_service <- function(net, variant = "exchange", denominator = nrow(net$nodes) - 1) {
  g <- stop_graph(net, variant)
  bus <- service_subgraph(g)
  incoming <- igraph::strength(bus, mode = "in", weights = igraph::E(bus)$trips_per_hour)
  outgoing <- igraph::strength(bus, mode = "out", weights = igraph::E(bus)$trips_per_hour)
  reachable <- igraph::ego_size(g, order = max(igraph::vcount(g) - 1L, 0L), mode = "out") - 1
  data.frame(stop_id = igraph::V(g)$name, frequency = as.numeric(pmax(incoming, outgoing)),
    reachable = as.numeric(reachable), reach_share = if (denominator > 0) reachable / denominator else 0)
}
equity_access <- function(net, kernel, variant = "exchange", denominator = nrow(net$nodes) - 1) {
  m <- equity_service(net, variant, denominator)
  equity_assert(all(m$stop_id %in% colnames(kernel)), "Scenario contains a node without a fixed location.")
  as.vector(kernel[, m$stop_id, drop = FALSE] %*% (m$frequency * m$reach_share))
}

# Recompute both the published handoff and the network-compatible definition.
# The latter is exactly 07b's exchange_fixed variant, including Vernon's scope.
equity_prepare <- function() {
  equity_assert(requireNamespace("sf", quietly = TRUE), "Install sf as described in README.md.")
  published <- equity_read("data/processed/census/da_accessibility.csv", "dauid")
  study <- sf::st_read("data/processed/census/da_accessibility.gpkg", layer = "da_accessibility", quiet = TRUE)
  equity_assert(sf::st_crs(study)$epsg == 3005, "Expected EPSG:3005 Census geometry.")
  order <- match(paste(published$city, published$dauid), paste(study$city, study$dauid))
  equity_assert(!anyNA(order) && !anyDuplicated(order), "Census CSV/GPKG keys disagree.")
  study <- study[order, ]
  locations <- equity_read("data/processed/census/stop_to_da.csv", c("final_node_id", "dauid"))
  reference <- equity_read(equity_network_inputs[["retention"]])
  points <- sf::st_point_on_surface(sf::st_geometry(study))
  tables <- contexts <- validations <- list()
  for (city in equity_config$cities) {
    idx <- which(published$city == city)
    x <- published[idx, ]
    wk_full <- read_stop_network(city, "weekday")
    su_full <- read_stop_network(city, "sunday")
    keep <- system_stop_ids(city)
    wk <- restrict_network(wk_full, keep)
    su <- restrict_network(su_full, keep)
    equity_assert(all(su$nodes$stop_id %in% wk$nodes$stop_id), "Sunday has a stop outside the weekday base.")
    loc <- locations[locations$city == city, ]
    equity_assert(!anyDuplicated(loc$final_node_id), "Duplicate canonical node locations.")
    stops <- sf::st_transform(sf::st_as_sf(loc, coords = c("longitude", "latitude"), crs = 4326), 3005)
    d <- matrix(as.numeric(sf::st_distance(points[idx], stops)), nrow = length(idx))
    kernel <- exp(-d / equity_config$decay_m) * (d <= equity_config$max_access_m)
    colnames(kernel) <- loc$final_node_id
    footprint <- sf::st_union(sf::st_buffer(stops[loc$final_node_id %in% keep, ], equity_config$study_buffer_m))
    x$in_system <- lengths(sf::st_intersects(study[idx, ], footprint)) > 0
    for (day in c("weekday", "sunday")) {
      full <- if (day == "weekday") wk_full else su_full
      net <- if (day == "weekday") wk else su
      published_score <- equity_access(full, kernel, "service", nrow(full$nodes) - 1)
      err <- max(abs(published_score - x[[paste0(day, "_accessibility")]]))
      equity_assert(err < 1e-8, paste("Published accessibility reconstruction failed:", city, day))
      x[[paste0(day, "_published")]] <- published_score
      x[[paste0(day, "_exchange_fixed")]] <- equity_access(net, kernel, "exchange", nrow(wk$nodes) - 1)
      validations[[paste(city, day)]] <- data.frame(city, day_type = day,
        published_max_abs_error = err, system_nodes = nrow(net$nodes),
        weekday_destination_base = nrow(wk$nodes))
    }
    # Recalculation is a validation, not a competing baseline: consume Mridul's
    # versioned primary values and explicit out-of-scope NA values for analysis.
    x <- apply_final_accessibility_handoff(x)
    own <- x[x$in_system, ]
    retention <- sum(own$population * own$sunday_exchange_fixed) /
      sum(own$population * own$weekday_exchange_fixed)
    expected <- reference$population_weighted_retention[reference$city == city & reference$variant == "exchange_fixed"]
    equity_assert(length(expected) == 1 && abs(retention - expected) < 1e-10,
      paste("Network-workstream accessibility reference disagrees:", city))
    tables[[city]] <- x
    contexts[[city]] <- list(city = city, data = own, kernel = kernel[x$in_system, , drop = FALSE],
      weekday = wk, sunday = su, canonical_nodes = loc,
      denominator = nrow(wk$nodes) - 1)
  }
  list(data = do.call(rbind, tables), contexts = contexts, validation = do.call(rbind, validations))
}

# Monetary ties stay together; thresholds come from all observed-income DAs
# in the fixed city footprint, before restricting to weekday-served DAs.
income_groups <- function(income) {
  good <- is.finite(income)
  equity_assert(sum(good) >= 3, "Too few observed incomes for terciles.")
  cuts <- as.numeric(quantile(income[good], c(1 / 3, 2 / 3), type = 7))
  group <- rep(NA_character_, length(income))
  group[good] <- ifelse(income[good] <= cuts[1], "lower",
    ifelse(income[good] <= cuts[2], "middle", "upper"))
  attr(group, "cuts") <- cuts
  group
}

# HC3 for OLS/WLS: robust covariance of the weighted design, including leverage
# adjustment. Student-t intervals with residual df are an approximation.
hc3_fit <- function(data, formula, weights = rep(1, nrow(data))) {
  equity_assert(all(is.finite(weights) & weights > 0), "Invalid regression weights.")
  data$.case_weight <- weights
  fit <- lm(formula, data = data, weights = .case_weight, na.action = na.fail)
  X <- model.matrix(fit)
  equity_assert(fit$rank == ncol(X) && df.residual(fit) > 0, "Regression design is rank deficient.")
  Z <- X * sqrt(weights)
  bread <- solve(crossprod(Z))
  leverage <- hatvalues(fit)
  equity_assert(all(leverage < 1 - 1e-8), "Unit regression leverage prevents HC3 inference.")
  adjusted <- (residuals(fit) * sqrt(weights) / (1 - leverage))^2
  covariance <- bread %*% crossprod(Z, Z * adjusted) %*% bread
  se <- sqrt(pmax(diag(covariance), 0))
  estimate <- coef(fit)
  df <- df.residual(fit)
  p <- 2 * pt(abs(estimate / se), df, lower.tail = FALSE)
  crit <- qt(.975, df)
  list(coefficients = data.frame(term = names(estimate), estimate = unname(estimate),
    std_error_hc3 = unname(se), conf_low = unname(estimate - crit * se),
    conf_high = unname(estimate + crit * se), p_value = unname(p)),
    fit = fit, covariance = covariance,
    diagnostics = data.frame(n = nrow(data), residual_df = df, r_squared = summary(fit)$r.squared,
      adjusted_r_squared = summary(fit)$adj.r.squared, rmse = sqrt(mean(residuals(fit)^2)),
      max_leverage = max(leverage), max_cooks_distance = max(cooks.distance(fit))))
}
partial_spearman <- function(income, outcome, density) {
  # Residualize ranks on ranked density, retaining zeros and tied observations.
  a <- residuals(lm(rank(income) ~ rank(density)))
  b <- residuals(lm(rank(outcome) ~ rank(density)))
  cor(a, b)
}
weighted_gini <- function(x, weight) {
  good <- is.finite(x) & is.finite(weight) & weight > 0
  x <- x[good]; weight <- weight[good]
  if (!length(x) || sum(x * weight) == 0) return(NA_real_)
  ord <- order(x); x <- x[ord]; weight <- weight[ord]
  p <- c(0, cumsum(weight) / sum(weight))
  l <- c(0, cumsum(x * weight) / sum(x * weight))
  1 - sum(diff(p) * (head(l, -1) + tail(l, -1)))
}
