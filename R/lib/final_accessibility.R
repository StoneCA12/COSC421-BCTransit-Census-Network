# Shared handoff contract for Mridul, Kaedyn, Bao and Emmanuel.
# No geometry, packages or graph construction are needed to READ the handoff.
final_accessibility_version <- "exchange_fixed_v1"
final_accessibility_dir <- "data/processed/accessibility"

access_assert <- function(ok, message) {
  if (!isTRUE(ok)) stop(message, call. = FALSE)
}
access_key <- function(x) paste(x$city, x$dauid, sep = ":")
access_close <- function(x, y, tolerance = 1e-8) {
  length(x) == length(y) && identical(is.na(x), is.na(y)) &&
    all(abs(x[!is.na(x)] - y[!is.na(y)]) <= tolerance)
}
validate_final_accessibility <- function(x, include_excluded = FALSE) {
  required <- c("city", "dauid", "model_version", "accessibility_variant", "in_system",
    "population", "population_density_km2", "median_household_income_2020",
    "weekday_accessibility", "sunday_accessibility", "accessibility_loss",
    "accessibility_loss_pct", "retained_accessibility", "weekday_network_nodes",
    "sunday_network_nodes", "reachability_denominator")
  access_assert(all(required %in% names(x)), "Final accessibility schema is incomplete.")
  access_assert(nrow(x) > 0 && !anyDuplicated(access_key(x)), "Empty or duplicate city/DA handoff keys.")
  access_assert(all(x$model_version == final_accessibility_version) &&
    all(x$accessibility_variant == "exchange_fixed"), "Unexpected accessibility definition/version.")
  access_assert(all(grepl("^59[0-9]{6}$", x$dauid)), "Invalid BC DA identifiers.")
  access_assert(!anyNA(x$in_system), "Missing study-area membership.")
  if (!include_excluded) access_assert(all(x$in_system), "Excluded DAs in primary handoff.")
  numeric <- unlist(x[vapply(x, is.numeric, logical(1))], use.names = FALSE)
  access_assert(!any(is.infinite(numeric) | is.nan(numeric)), "Inf/NaN in accessibility handoff.")
  own <- x[x$in_system, ]
  access_assert(!anyNA(own$weekday_accessibility) && !anyNA(own$sunday_accessibility) &&
    all(own$weekday_accessibility >= 0 & own$sunday_accessibility >= 0), "Invalid primary scores.")
  access_assert(all(x$reachability_denominator == x$weekday_network_nodes - 1),
    "Reachability base must stay fixed at weekday system nodes minus one.")
  access_assert(access_close(own$accessibility_loss, own$weekday_accessibility - own$sunday_accessibility),
    "Raw accessibility losses disagree with scores.")
  positive <- own$weekday_accessibility > 0
  access_assert(all(is.na(own$accessibility_loss_pct[!positive])) &&
    all(is.na(own$retained_accessibility[!positive])), "Zero weekday denominators must yield NA.")
  access_assert(access_close(own$retained_accessibility[positive],
    own$sunday_accessibility[positive] / own$weekday_accessibility[positive]) &&
    access_close(own$accessibility_loss_pct[positive], 100 * (1 - own$retained_accessibility[positive])),
    "Percentage loss or retention formula mismatch.")
  excluded <- x[!x$in_system, ]
  if (nrow(excluded)) access_assert(all(is.na(excluded$weekday_accessibility)) &&
    all(is.na(excluded$sunday_accessibility)), "Out-of-scope primary scores must be NA, not zero.")
  invisible(TRUE)
}
read_final_accessibility <- function(include_excluded = FALSE, dir = final_accessibility_dir) {
  path <- file.path(dir, if (include_excluded) "da_accessibility_all_das.csv" else "da_accessibility.csv")
  access_assert(file.exists(path), "Final accessibility handoff missing. Run Rscript R/07c_finalize_accessibility.R.")
  x <- read.csv(path, stringsAsFactors = FALSE, colClasses = c(dauid = "character"))
  validate_final_accessibility(x, include_excluded)
  x
}

# Consumers may independently reconstruct graph scores for scenario kernels, but
# must validate AND take their baseline values from the shared primary handoff.
apply_final_accessibility_handoff <- function(candidate) {
  final <- read_final_accessibility(include_excluded = TRUE)
  index <- match(access_key(candidate), access_key(final))
  access_assert(!anyNA(index) && !anyDuplicated(access_key(candidate)), "Consumer has unknown/duplicate city/DA keys.")
  final <- final[index, ]
  access_assert(identical(candidate$in_system, final$in_system), "Consumer study area differs from final handoff.")
  for (column in c("population", "population_density_km2", "median_household_income_2020")) {
    access_assert(access_close(candidate[[column]], final[[column]]), paste("Consumer Census mismatch:", column))
  }
  own <- final$in_system
  for (day in c("weekday", "sunday")) {
    column <- paste0(day, "_exchange_fixed")
    score <- final[[paste0(day, "_accessibility")]]
    access_assert(access_close(candidate[[column]][own], score[own]),
      paste("Consumer score differs from canonical handoff:", day))
    candidate[[column]] <- score
    candidate[[paste0(day, "_accessibility")]] <- score
  }
  candidate$model_version <- final$model_version
  for (column in c("accessibility_loss", "accessibility_loss_pct", "retained_accessibility"))
    candidate[[column]] <- final[[column]]
  candidate
}

# Both statistics are named explicitly: the ratio of weighted access totals has
# implicit baseline-access weights; the mean of DA ratios has population weights.
summarise_final_accessibility <- function(x) {
  own <- x$weekday_accessibility > 0 & !is.na(x$population) & x$population > 0
  served <- x[own, ]
  data.frame(city = x$city[1], model_version = final_accessibility_version,
    das = nrow(x), population = sum(x$population, na.rm = TRUE),
    missing_population = sum(is.na(x$population)), missing_density = sum(is.na(x$population_density_km2)),
    missing_income = sum(is.na(x$median_household_income_2020)),
    weekday_zero_access_das = sum(x$weekday_accessibility == 0),
    sunday_zero_access_das = sum(x$sunday_accessibility == 0),
    weekday_served_population = sum(served$population),
    ratio_of_population_weighted_access = sum(served$population * served$sunday_accessibility) /
      sum(served$population * served$weekday_accessibility),
    population_weighted_mean_da_retention = weighted.mean(served$retained_accessibility, served$population),
    share_weekday_served_population_losing_all = sum(served$population[served$sunday_accessibility == 0]) /
      sum(served$population), sunday_gains = sum(x$sunday_accessibility > x$weekday_accessibility + 1e-9))
}
