# Known-answer checks for the shared contract, including excluded vs zero access.
source("R/lib/final_accessibility.R")
rejects <- function(expr) stopifnot(inherits(tryCatch(force(expr), error = identity), "error"))
x <- data.frame(city = "fixture", dauid = c("59000001", "59000002", "59000003"),
  model_version = final_accessibility_version, accessibility_variant = "exchange_fixed", in_system = TRUE,
  population = 1, population_density_km2 = 10, median_household_income_2020 = c(NA, 50000, 60000),
  weekday_accessibility = c(1, 9, 0), sunday_accessibility = c(1, 0, 0),
  accessibility_loss = c(0, 9, 0), accessibility_loss_pct = c(0, 100, NA),
  retained_accessibility = c(1, 0, NA), weekday_network_nodes = 10,
  sunday_network_nodes = 5, reachability_denominator = 9)
validate_final_accessibility(x)
s <- summarise_final_accessibility(x)
# Ratio of weighted totals = 1/10; mean of ratios = (1+0)/2. Zero-weekday
# residents remain in the dataset but do not receive a fabricated ratio.
stopifnot(abs(s$ratio_of_population_weighted_access - .1) < 1e-12,
  abs(s$population_weighted_mean_da_retention - .5) < 1e-12,
  s$weekday_zero_access_das == 1, s$missing_income == 1)
rejects(validate_final_accessibility(transform(x, reachability_denominator = 4)))
rejects(validate_final_accessibility(transform(x, model_version = "unknown")))
rejects(validate_final_accessibility(rbind(x, x[1, ])))
rejects(validate_final_accessibility(transform(x, sunday_accessibility = Inf)))
bad <- x; bad$retained_accessibility[3] <- 0
rejects(validate_final_accessibility(bad))
outside <- x[3, ]; outside$in_system <- FALSE
outside$weekday_accessibility <- outside$sunday_accessibility <- NA_real_
outside$accessibility_loss <- NA_real_
validate_final_accessibility(outside, include_excluded = TRUE)
rejects(validate_final_accessibility(outside))
outside$weekday_accessibility <- 0
rejects(validate_final_accessibility(outside, include_excluded = TRUE))
cat("Final accessibility contract known-answer tests passed.\n")
