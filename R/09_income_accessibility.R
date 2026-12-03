# RQ2: income and weekday access, adjusting for population density.
# RQ3: income and Sunday percentage loss, adjusting for population density.
# Run from the project root. Uses the checked-in Census handoff, not raw Census.
if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
source("R/lib/equity_analysis.R")
out_dir <- "data/processed/equity"
figure_dir <- "figures/equity"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(figure_dir, recursive = TRUE, showWarnings = FALSE)
prepared <- equity_prepare()
equity_save(prepared$data, out_dir, "da_analysis.csv")
equity_save(prepared$validation, out_dir, "accessibility_validation.csv")

coefficients <- diagnostics <- samples <- associations <- groups <- exclusions <- list()
for (city in equity_config$cities) for (variant in c("exchange_fixed", "published")) {
  x <- prepared$data[prepared$data$city == city, ]
  if (variant == "exchange_fixed") x <- x[x$in_system, ]
  x$income_tercile <- income_groups(x$median_household_income_2020)
  x$income_10k <- x$median_household_income_2020 / 10000
  x$log_density <- log1p(x$population_density_km2)
  x$weekday_score <- x[[paste0("weekday_", variant)]]
  x$sunday_score <- x[[paste0("sunday_", variant)]]
  x$loss_pct <- ifelse(x$weekday_score > 0, 100 * (1 - x$sunday_score / x$weekday_score), NA_real_)
  for (rq in c("RQ2", "RQ3")) {
    x$outcome <- if (rq == "RQ2") log1p(x$weekday_score) else x$loss_pct
    census_ok <- is.finite(x$income_10k) & x$income_10k > 0 & is.finite(x$log_density)
    ok <- census_ok & is.finite(x$outcome)
    z <- x[ok, ]
    key <- paste(city, variant, rq)
    samples[[key]] <- data.frame(city, variant, rq, footprint_das = nrow(x),
      missing_income = sum(!is.finite(x$income_10k)), missing_density = sum(!is.finite(x$log_density)),
      zero_weekday_access = sum(x$weekday_score == 0),
      zero_weekday_with_observed_census = sum(x$weekday_score == 0 & census_ok),
      missing_census_or_invalid_income = sum(!census_ok),
      undefined_loss_after_census_exclusion = sum(census_ok & !is.finite(x$outcome)),
      included = nrow(z), sunday_increases_included = sum(z$sunday_score > z$weekday_score + 1e-9))
    for (i in seq_len(nrow(x))) exclusions[[paste(key, i)]] <- data.frame(city, variant, rq,
      dauid = x$dauid[i], included = ok[i],
      missing_income = !is.finite(x$income_10k[i]),
      missing_density = !is.finite(x$log_density[i]),
      invalid_income = is.finite(x$income_10k[i]) && x$income_10k[i] <= 0,
      undefined_loss = rq == "RQ3" && x$weekday_score[i] == 0)
    associations[[key]] <- data.frame(city, variant, rq, n = nrow(z),
      spearman_income_outcome = cor(z$income_10k, z$outcome, method = "spearman"),
      spearman_density_outcome = cor(z$population_density_km2, z$outcome, method = "spearman"),
      spearman_income_density = cor(z$income_10k, z$population_density_km2, method = "spearman"),
      partial_spearman_income_outcome_density = partial_spearman(z$income_10k, z$outcome, z$population_density_km2))
    specs <- c(unadjusted = "outcome ~ income_10k",
      density_adjusted = "outcome ~ income_10k + log_density",
      density_spline = "outcome ~ income_10k + splines::ns(log_density, df = 3)",
      population_weighted = "outcome ~ income_10k + log_density",
      log_income = "outcome ~ log(income_10k) + log_density")
    if (rq == "RQ3") specs <- c(specs, absolute_loss = "outcome ~ income_10k + log_density")
    for (spec in names(specs)) {
      y <- z
      if (spec == "population_weighted") y <- y[is.finite(y$population) & y$population > 0, ]
      if (spec == "absolute_loss") y$outcome <- y$weekday_score - y$sunday_score
      weights <- if (spec == "population_weighted") y$population else rep(1, nrow(y))
      result <- hc3_fit(y, as.formula(specs[[spec]]), weights)
      meta <- data.frame(city, variant, rq, specification = spec,
        outcome = if (rq == "RQ2") "log1p_weekday_access" else
          if (spec == "absolute_loss") "absolute_weekday_minus_sunday_access" else "sunday_loss_percentage_points")
      model_key <- paste(key, spec)
      coefficients[[model_key]] <- cbind(meta, result$coefficients)
      diagnostics[[model_key]] <- cbind(meta, result$diagnostics,
        income_density_vif = 1 / (1 - cor(y$income_10k, y$log_density)^2))
    }
  }
  for (g in c("lower", "middle", "upper")) {
    z <- x[which(x$income_tercile == g), ]
    pop <- z$population
    served <- z$weekday_score > 0
    groups[[paste(city, variant, g)]] <- data.frame(city, variant, income_tercile = g,
      das = nrow(z), income_min = min(z$median_household_income_2020),
      income_max = max(z$median_household_income_2020), population = sum(pop),
      median_density_km2 = median(z$population_density_km2),
      mean_weekday_access = mean(z$weekday_score),
      population_weighted_weekday_access = weighted.mean(z$weekday_score, pop),
      population_weighted_sunday_access = weighted.mean(z$sunday_score, pop),
      ratio_of_population_weighted_access = sum(pop * z$sunday_score) / sum(pop * z$weekday_score),
      median_loss_pct_served = median(z$loss_pct[served]),
      population_weighted_mean_loss_pct_served = weighted.mean(z$loss_pct[served], pop[served]),
      zero_weekday_das = sum(!served), zero_sunday_das = sum(z$sunday_score == 0))
  }
}
coefs <- do.call(rbind, coefficients)
coefs$p_holm_primary_family <- NA_real_
# Six prespecified primary income tests: Holm correction separately for the
# three cities in each RQ. Sensitivities are exploratory, not extra confirmations.
for (rq in c("RQ2", "RQ3")) {
  idx <- which(coefs$variant == "exchange_fixed" & coefs$rq == rq &
    coefs$specification == "density_adjusted" & coefs$term == "income_10k")
  coefs$p_holm_primary_family[idx] <- p.adjust(coefs$p_value[idx], method = "holm")
}
equity_save(coefs, out_dir, "regression_coefficients.csv")
equity_save(do.call(rbind, diagnostics), out_dir, "model_diagnostics.csv")
equity_save(do.call(rbind, samples), out_dir, "model_samples.csv")
equity_save(do.call(rbind, exclusions), out_dir, "sample_membership.csv")
equity_save(do.call(rbind, associations), out_dir, "rank_associations.csv")
equity_save(do.call(rbind, groups), out_dir, "income_tercile_summary.csv")

primary <- coefs[coefs$variant == "exchange_fixed" & coefs$specification == "density_adjusted" &
  coefs$term == "income_10k", ]
if (requireNamespace("ggplot2", quietly = TRUE)) {
  library(ggplot2)
  primary$question <- ifelse(primary$rq == "RQ2", "RQ2: log(1 + weekday access)", "RQ3: Sunday loss (percentage points)")
  plot <- ggplot(primary, aes(x = estimate, y = title_city(city))) +
    geom_vline(xintercept = 0, color = "grey65", linetype = 2) +
    geom_segment(aes(x = conf_low, xend = conf_high, yend = title_city(city)), linewidth = 0.8, color = "#235789") +
    geom_point(size = 3, color = "#235789") + facet_wrap(~question, scales = "free_x") +
    labs(title = "Income associations after adjusting for population density",
      subtitle = "Change per $10,000 higher median household income; 95% HC3 intervals",
      x = "Income coefficient (outcome units)", y = NULL,
      caption = "City systems with exchange transfers and a fixed weekday reachability base.\nRQ2 retains zero access; RQ3 excludes undefined percentage loss. Observational DA associations.") +
    theme_minimal(base_size = 12) + theme(panel.grid.minor = element_blank(), plot.caption = element_text(hjust = 0))
  ggsave(file.path(figure_dir, "adjusted_income_associations.png"), plot, width = 11, height = 4.8, dpi = 180, bg = "white")
}
equity_manifest(c(equity_input_paths(), "R/09_income_accessibility.R", "R/lib/equity_analysis.R",
  "R/lib/network_resilience.R", "R/lib/gtfs_helpers.R"), out_dir)
print(primary[c("city", "rq", "estimate", "conf_low", "conf_high", "p_value", "p_holm_primary_family")], row.names = FALSE)
cat("RQ2/RQ3 outputs saved to", out_dir, "\n")
