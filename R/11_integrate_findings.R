# Generate the integrated write-up from evaluated outputs and network references.
if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
source("R/lib/equity_analysis.R")
coef <- equity_read("data/processed/equity/regression_coefficients.csv")
samples <- equity_read("data/processed/equity/model_samples.csv")
ranks <- equity_read("data/processed/equity/rank_associations.csv")
scenario <- equity_read("data/processed/improvements/scenario_summary.csv")
budgets <- equity_read("data/processed/improvements/service_budgets.csv")
net <- equity_read("data/processed/improvements/network_comparison.csv", "baseline_hub_id")
candidate <- equity_read("data/processed/improvements/route_candidate_evaluation.csv")
reference <- equity_read("data/reference/network/cross_city_indicators.csv")
retention <- equity_read("data/reference/network/accessibility_retention.csv")
primary <- coef[coef$variant == "exchange_fixed" & coef$specification == "density_adjusted" & coef$term == "income_10k", ]
find_scenario <- function(city, strategy, group = "all", variant = "exchange_fixed") {
  scenario[scenario$city == city & scenario$strategy == strategy & scenario$income_group == group & scenario$variant == variant, ]
}
ref_value <- function(city, indicator) {
  value <- reference$value[reference$city == city & reference$indicator == indicator]
  equity_assert(length(value) == 1, paste("Missing network reference:", indicator))
  value
}
fmt_p <- function(x) ifelse(x < .001, "<0.001", sprintf("%.3f", x))
model_rows <- function(rq) {
  do.call(c, lapply(equity_config$cities, function(city) {
    z <- primary[primary$city == city & primary$rq == rq, ]
    n <- samples$included[samples$city == city & samples$variant == "exchange_fixed" & samples$rq == rq]
    sprintf("| %s | %d | %.3f | [%.3f, %.3f] | %s | %s |", title_city(city), n,
      z$estimate, z$conf_low, z$conf_high, fmt_p(z$p_value), fmt_p(z$p_holm_primary_family))
  }))
}
report <- c("# Income, Sunday service improvements, and network resilience", "",
  "Emmanuel Okoye · RQ2, income side of RQ3, and RQ5; integrated with the completed RQ1/RQ3/RQ4 network work.", "",
  "Representative dates: Tuesday 2026-11-17 and Sunday 2026-11-15. Census population/geography: 2021; median household income: 2020.", "",
  "## Findings", "",
  "- **RQ2:** lower-income DAs have higher weekday accessibility in all three systems, even after adjusting for measured population density. Density explains part of the raw association, but not all of it.",
  "- **RQ3:** there is no common income gradient in Sunday percentage loss. Kelowna and Kamloops have uncertain adjusted associations; in Vernon, lower-income DAs have greater adjusted percentage losses. This qualifies the network report's unadjusted income-tercile comparison.",
  "- **RQ5:** at an equal 10% increase in Sunday scheduled revenue bus-hours, one selected route boost per city produces larger aggregate and lower-income accessibility gains than a uniform proportional increase. These are frequency benefits: the selected routes add no coverage or structural redundancy. The overall accessibility Gini rises, so the scenarios do not demonstrate a general reduction in inequality.", "",
  "## Common definitions and connection to the network results", "",
  "The versioned primary baseline is **exchange_fixed_v1**, read from `data/processed/accessibility/da_accessibility.csv`. The equity and scenario workflows validate their independent reconstruction and consume that handoff; out-of-scope DAs have NA primary scores and are excluded through `in_system`. The original 03 scores remain a separately named sensitivity. See `report/accessibility_handoff.md` for the complete contract.", "",
  "The main index is the network workstream's **exchange_fixed** definition: sum `F × R × exp(-distance/400)` over stops within 800 m of each DA's point-on-surface. `F` is the maximum incoming/outgoing **bus** frequency; walking links contribute no frequency. `R` is outward reachable destinations divided by **weekday system stops minus one** on both days. The fixed base counts destinations lost on Sunday and stays fixed under the improvements.", "",
  "Exchange bays with the same exchange name are linked in both directions within 200 m, at 1.2 m/s. These links represent existing transfer opportunities and are part of every baseline and comparator; they are not a zero-cost RQ5 improvement. Each system is the largest weak component of its weekday exchange-linked graph. This retains all Kelowna and Kamloops stops and excludes the separate Shuswap component from Vernon (268 weekday / 231 Sunday stops). The DA footprint remains fixed across all RQ5 comparisons.", "",
  "The published Census handoff is reproduced first, to an absolute tolerance of 1e-8. The main index then reproduces the completed network workstream's city-level retention to 1e-10. Published scores, including the full Vernon feed and day-specific denominator, are retained as a sensitivity analysis. They change several assumptions together, so that sensitivity is not a clean estimate of any single modeling effect.", "",
  "| System | Main DAs | Published DAs | Sunday / weekday accessibility, main | As published | Sunday stops connected after exchange transfers |",
  "|---|---:|---:|---:|---:|---:|")
for (city in equity_config$cities) {
  m <- retention[retention$city == city & retention$variant == "exchange_fixed", ]
  p <- retention[retention$city == city & retention$variant == "published", ]
  report <- c(report, sprintf("| %s | %d | %d | %.1f%% | %.1f%% | %.0f%% |", title_city(city),
    m$das, p$das, 100 * m$population_weighted_retention, 100 * p$population_weighted_retention,
    100 * ref_value(city, "Pairs among Sunday stops still connected")))
}
report <- c(report, "",
  "Accessibility retention in these tables is **the ratio of population-weighted Sunday and weekday access means**, not the mean of DA retention percentages. It gives greater influence to DAs with high baseline access. A separately reported population-weighted mean percentage loss treats each resident's DA percentage equally; the two statistics can move differently.", "",
  "## RQ2: income and accessibility after adjusting for density", "",
  "Separate city regressions fit `log(1 + weekday accessibility) ~ income/$10,000 + log(1 + population density)`. Zero-access DAs are included. Missing/suppressed income or density is excluded without imputation. HC3 heteroskedasticity-robust standard errors and approximate residual-df t intervals are used. The table reports the income slope; negative means less access at higher income, holding the modeled density term constant.", "",
  "| System | DAs | Income coefficient per $10,000 | 95% HC3 interval | Raw p | Holm p, 3 cities |",
  "|---|---:|---:|---:|---:|---:|", model_rows("RQ2"), "")
for (city in equity_config$cities) {
  z <- primary[primary$city == city & primary$rq == "RQ2", ]
  raw <- coef[coef$city == city & coef$variant == "exchange_fixed" & coef$rq == "RQ2" & coef$specification == "unadjusted" & coef$term == "income_10k", ]
  report <- c(report, sprintf("- **%s:** the income slope changes from %.3f unadjusted to %.3f after density adjustment. A $10,000 higher income is associated with %.1f%% lower **1 + accessibility**, conditional on this model; this is not a percentage effect on the untransformed score.",
    title_city(city), raw$estimate, z$estimate, 100 * (1 - exp(z$estimate))))
}
report <- c(report, "",
  "The negative association persists with a three-df density spline, population-weighted regression, log income, and the published accessibility definition. Partial Spearman correlations adjusting ranked income and access for ranked density are also negative in all three cities. The result supports an income association beyond the modeled density term; it does not establish an income effect independent of all urban form or residential selection.", "",
  "![Adjusted income associations](../figures/equity/adjusted_income_associations.png)", "",
  "## RQ3: income and Sunday accessibility loss", "",
  "The primary outcome is `100 × (weekday − Sunday) / weekday`, in percentage points. It is modeled against income/$10,000 and log(1 + density). Only DAs with positive weekday access have a defined percentage loss. Excluding zero-weekday DAs is a denominator rule, not evidence that those DAs are adequately served. Negative losses are retained where Sunday access is greater; the published Vernon sensitivity includes seven such DAs.", "",
  "| System | Weekday-served DAs | Income coefficient, loss pp per $10,000 | 95% HC3 interval | Raw p | Holm p, 3 cities |",
  "|---|---:|---:|---:|---:|---:|", model_rows("RQ3"), "",
  "In Kelowna and Kamloops, the intervals include zero. This does not establish equal losses by income. Vernon's negative slope means a $10,000 lower income is associated with about 2.6 additional loss percentage points at the same modeled density; its Holm-adjusted p is 0.028. The direction persists with a density spline and population weighting, although the weighted estimate is smaller and less precise.", "",
  "The published Kelowna index yields a positive adjusted slope of about 1.99 pp per $10,000 (raw p < 0.001), compared with 0.88 pp and an interval crossing zero in the exchange-linked main analysis. The apparent higher-income disadvantage is therefore sensitive to the accessibility definition. Vernon's adjusted negative slope persists in the published definition. Descriptive income terciles cannot substitute for this density-adjusted analysis.", "",
  "Absolute losses give a different perspective: the adjusted absolute-loss income slopes are negative in all three systems. Lower-income areas can lose more index units because they start with more service, even where their proportional losses are not greater. Both outcomes are exported; they should not be treated as interchangeable answers to RQ3.", "",
  "### Samples and robustness", "",
  "| System | Main footprint DAs | Missing income | RQ2 included, zeros retained | RQ3 excluded for zero weekday access after Census exclusions | RQ3 included |",
  "|---|---:|---:|---:|---:|---:|")
for (city in equity_config$cities) {
  a <- samples[samples$city == city & samples$variant == "exchange_fixed" & samples$rq == "RQ2", ]
  b <- samples[samples$city == city & samples$variant == "exchange_fixed" & samples$rq == "RQ3", ]
  report <- c(report, sprintf("| %s | %d | %d | %d | %d | %d |", title_city(city), a$footprint_das,
    a$missing_income, a$included, b$undefined_loss_after_census_exclusion, b$included))
}
report <- c(report, "",
  "Model outputs include unadjusted and adjusted fits, a density spline, population weights, log income, absolute loss for RQ3, rank associations, diagnostics, and record-level inclusion flags. Holm adjustment is applied separately to the three primary income tests in each RQ. Sensitivities are exploratory. Fits are city-specific, so overlapping city/DA footprints are never pooled as independent observations. HC3 does not correct spatial dependence between nearby DAs; the inferential results are indicative ecological associations, not causal or spatially independent evidence.", "",
  "## RQ5: one targeted Sunday improvement per city", "",
  "### Intervention and equal service budget", "",
  "The budget is **10% of each city's existing Sunday scheduled revenue bus-hours**, calculated trip by trip from first departure to final arrival, including intermediate dwell. Both strategies spend exactly that city's budget. This is a comparable service-input proxy, not an operating-dollar or fleet budget: deadheading, terminal layover, driver scheduling, integer departures and vehicle circulation are not modeled.", "",
  "The **untargeted comparator** increases every existing Sunday trip template by the same 10%. It preserves routes, trip patterns, coverage and running times. The **targeted scenario** puts the entire same budget into one route's observed Sunday patterns, or weekday patterns if the route is absent on Sunday. Every segment of every template receives the same multiplier. Additions are fractional expected trip copies, with frequency divided by the unchanged Sunday operating span. Existing edge travel times stay fixed; newly restored edges use template times. There are no invented shortcuts or independent free edge-frequency increases.", "",
  "The selection objective is the population-weighted **recovery of weekday accessibility deficit in the lower-income third of DAs**, capped at each DA's weekday score. Income cuts use all observed-income DAs in the fixed city footprint; ties stay together. Candidates that cannot absorb the budget within one extra weekday route's observed revenue hours are excluded. The eligible route with the largest modeled objective is selected; ties use total access gain, then route ID. Candidate rankings are exported. This is an in-model, in-sample planning comparison optimized for a stated objective, not independent evidence of field effectiveness or a global optimum over all possible service changes.", "",
  "| System | Selected Sunday route | Extra revenue hours, each strategy | Extra targeted trip equivalents | Sunday pattern multiplier added |",
  "|---|---|---:|---:|---:|")
for (city in equity_config$cities) {
  b <- budgets[budgets$city == city & budgets$strategy == "targeted", ]
  c <- candidate[candidate$city == city & candidate$selected, ]
  report <- c(report, sprintf("| %s | %s: %s | %.3f | %.2f | %.3f |", title_city(city), b$selected_route_id,
    b$selected_route_name, b$actual_added_revenue_hours, b$expected_added_trips, c$multiplier))
}
report <- c(report, "",
  "These are all boosts to existing Sunday routes. There is exactly one selected targeted Sunday scenario per city. The baseline and equal-budget comparator are evaluation references, not additional proposed interventions.", "",
  "### Evaluated benefits and tradeoffs", "",
  "| System | Lower-income access gain, targeted / untargeted | All-DA access gain, targeted / untargeted | Accessibility retained, baseline → untargeted → targeted | Newly served residents, targeted |",
  "|---|---:|---:|---:|---:|")
integration <- list()
for (city in equity_config$cities) {
  t <- find_scenario(city, "targeted"); u <- find_scenario(city, "untargeted"); b <- find_scenario(city, "baseline")
  tl <- find_scenario(city, "targeted", "lower"); ul <- find_scenario(city, "untargeted", "lower")
  report <- c(report, sprintf("| %s | %.1f%% / %.1f%% | %.1f%% / %.1f%% | %.1f%% → %.1f%% → %.1f%% | %d |",
    title_city(city), tl$relative_access_gain_pct, ul$relative_access_gain_pct, t$relative_access_gain_pct,
    u$relative_access_gain_pct, 100 * b$retention_ratio, 100 * u$retention_ratio, 100 * t$retention_ratio, t$newly_served_population))
  n <- net[net$city == city & net$strategy == "targeted", ]
  integration[[city]] <- data.frame(city, selected_route_id = budgets$selected_route_id[budgets$city == city & budgets$strategy == "targeted"],
    rq2_adjusted_income_slope = primary$estimate[primary$city == city & primary$rq == "RQ2"],
    rq3_adjusted_income_slope = primary$estimate[primary$city == city & primary$rq == "RQ3"],
    baseline_accessibility_retained = b$retention_ratio, untargeted_accessibility_retained = u$retention_ratio,
    targeted_accessibility_retained = t$retention_ratio, targeted_lower_income_gain_pct = tl$relative_access_gain_pct,
    untargeted_lower_income_gain_pct = ul$relative_access_gain_pct,
    baseline_access_gini = b$weighted_gini, targeted_access_gini = t$weighted_gini,
    sunday_betweenness_centralization = n$betweenness_centralization,
    sunday_hub_closure_pair_loss = n$baseline_hub_pair_loss,
    newly_served_population = t$newly_served_population)
}
report <- c(report, "",
  "The 10% comparator gain is exact under this index: proportional frequency increases with fixed topology scale every nonzero DA score by 1.10. The targeted gains are larger for the stated lower-income objective, and their total access gains are also larger. That does not guarantee better outcomes for every DA, every income group, or every equity measure.", "",
  "| System | Access Gini, baseline / untargeted / targeted | Mean resident DA loss, untargeted / targeted | Existing Sunday hub closure: pairs lost, baseline / targeted |",
  "|---|---:|---:|---:|")
for (city in equity_config$cities) {
  b <- find_scenario(city, "baseline"); u <- find_scenario(city, "untargeted"); t <- find_scenario(city, "targeted")
  bn <- net[net$city == city & net$strategy == "baseline", ]; tn <- net[net$city == city & net$strategy == "targeted", ]
  report <- c(report, sprintf("| %s | %.3f / %.3f / %.3f | %.1f%% / %.1f%% | %.1f%% / %.1f%% |",
    title_city(city), b$weighted_gini, u$weighted_gini, t$weighted_gini,
    u$mean_loss_pct_served, t$mean_loss_pct_served, 100 * bn$baseline_hub_pair_loss, 100 * tn$baseline_hub_pair_loss))
}
report <- c(report, "",
  "The Gini uses all DAs in the city footprint, weighted by their Census population; it measures dispersion of access, not an income-specific disparity. Targeting increases it in each city because gains concentrate on particular corridors. No selected scenario restores a zero-access DA, creates a new service edge, or changes the served stop set. Existing costs are fixed, so reachability, shortest-path efficiency, betweenness concentration and hub-closure damage are unchanged. Frequency benefits alone do not repair the structural weaknesses identified by RQ1/RQ4.", "",
  "Kelowna illustrates the difference between objectives: its selected route improves the ratio of population-weighted scores more, but the untargeted increase gives the smaller mean resident DA percentage loss. Vernon's Enderby/Vernon restoration is a close runner-up in the candidate screen: it restores 28 stops and would give nominal DA-point access to 8,132 residents, while scoring slightly below South Vernon on the selected lower-income capped-recovery objective. That screen result is a coverage tradeoff, not a second selected Vernon scenario. The selection should be revisited if coverage is the policy priority.", "",
  "The same allocations are also scored on a service-only graph with the fixed weekday base in `scenario_summary.csv`. This isolates sensitivity to exchange-transfer modeling without selecting additional interventions. The main comparisons remain conditional on the accessibility index and the chosen objective.", "",
  "![Equal-budget Sunday improvements](../figures/equity/sunday_improvement_comparison.png)", "",
  "## Integrated interpretation by city", "",
  "- **Kelowna:** exchange transfers remove the apparent fragmentation; the main Sunday access retention is 44.7%, rather than the published 33.3%. Lower income predicts higher weekday access, but its adjusted association with percentage loss is uncertain. Route 10 boosts modeled lower-income access efficiently, while leaving the Highway 97 bridge corridor and exchange-closure vulnerabilities unchanged. Neither extra frequency nor the better aggregate score resolves lost coverage or the greater dispersion of access.",
  "- **Kamloops:** 95.7% of weekday stops remain served and all Sunday-served stops connect, but Sunday betweenness centralization rises from 0.285 to 0.441 and about a quarter of connected stop pairs have paths at least 25% slower. There is no clear adjusted income gradient in percentage loss. Route 2 frequency additions help lower-income DAs, but do not undo detours or downtown hub dependence; waiting-time benefits are represented only indirectly by the frequency term.",
  "- **Vernon:** the own-system analysis retains 58.9% of weekday access, rather than the full-feed published 72.0%. Its central hub remains a severe single point of failure, and lower-income DAs have greater adjusted percentage losses despite relatively high weekday access. Route 5 improves the lower-income recovery objective; the near-tie with restoring route 60 shows why a coverage objective could select a different intervention. The selected boost leaves Downtown Exchange vulnerability and all unserved DA points unchanged.", "",
  "Across cities, RQ2 describes who lives near frequent, connected service; RQ3 describes how much of that index is lost on Sunday; RQ1/RQ4 describe how paths depend on hubs and alternative routes. The findings support efficient targeted frequency gains under the stated budget, with explicit coverage and inequality tradeoffs. They do not establish that every lower-income area is underserved, that Sunday income effects are uniform, or that frequency additions improve structural resilience.", "",
  "## Limits, provenance and reproduction", "",
  "The index uses straight-line access from a DA point-on-surface, not population-weighted residential locations, walking barriers, jobs, travel-time opportunities, transfer schedules or actual ridership. Whole rural DAs can have points far from service; resident counts refer to the whole DA and are not verified counts of people within walking distance. The Census and GTFS refer to different years. Missing income is not replaced, and income terciles are geographic summaries rather than household-level equity groups. Added service is a fractional template simulation with unchanged Sunday span and no vehicle feasibility or cost calibration. Estimates and intervention benefits are conditional on those assumptions.", "",
  "Network integration uses immutable reference CSVs and the shared library from commit `a71b7c23ae0d9f71ded8c4d9f812bb7b4da4b407`; see [reference provenance](../data/reference/network/README.md) and [the source network report](https://github.com/StoneCA12/COSC421-BCTransit-Census-Network/blob/a71b7c23ae0d9f71ded8c4d9f812bb7b4da4b407/report/network_resilience.md). Existing baseline and Census files are consumed without modification. Input manifests record file sizes and MD5 hashes, with R/package session information.", "",
  "From the repository root, with `igraph`, `sf` and `ggplot2` installed:", "",
  "```sh", "Rscript R/00_run_equity_improvements.R", "Rscript tests/test_equity_scenarios.R",
  "Rscript tests/validate_equity_outputs.R", "```", "",
  "Key machine-readable outputs:", "",
  "- `data/processed/equity/`: DA scores, regression coefficients and confidence intervals, sample membership/counts, rank associations, tercile summaries, diagnostics and reconstruction checks.",
  "- `data/processed/improvements/`: route rankings, exact service budgets, trip-copy allocations, exported scenario networks, per-DA outcomes, group summaries and structural comparisons.",
  "- `data/processed/integration/integrated_city_results.csv`: compact cross-workstream results supporting this report.")
dir.create("report", showWarnings = FALSE)
writeLines(report, "report/integrated_findings.md")
equity_save(do.call(rbind, integration), "data/processed/integration", "integrated_city_results.csv")
equity_manifest(c("R/11_integrate_findings.R", "data/processed/equity/regression_coefficients.csv",
  "data/processed/equity/model_samples.csv", "data/processed/improvements/scenario_summary.csv",
  "data/processed/improvements/service_budgets.csv", "data/processed/improvements/network_comparison.csv",
  "data/processed/improvements/route_candidate_evaluation.csv", "data/reference/network/cross_city_indicators.csv",
  "data/reference/network/accessibility_retention.csv"), "data/processed/integration")

if (requireNamespace("ggplot2", quietly = TRUE)) {
  library(ggplot2)
  plot_data <- scenario[scenario$variant == "exchange_fixed" & scenario$strategy != "baseline" &
    scenario$income_group %in% c("all", "lower"), ]
  plot_data$group <- ifelse(plot_data$income_group == "all", "All DAs", "Lower-income DAs")
  plot_data$strategy <- factor(plot_data$strategy, levels = c("untargeted", "targeted"),
    labels = c("Untargeted +10%", "Selected route"))
  plot <- ggplot(plot_data, aes(x = title_city(city), y = relative_access_gain_pct, fill = strategy)) +
    geom_col(position = position_dodge(width = .75), width = .65) +
    geom_text(aes(label = sprintf("%.1f%%", relative_access_gain_pct)),
      position = position_dodge(width = .75), vjust = -.35, size = 3.6) +
    facet_wrap(~group) + scale_fill_manual(values = c("#a9bdcc", "#235789"), name = NULL) +
    scale_y_continuous(expand = expansion(mult = c(0, .14))) +
    labs(title = "Targeted route boosts deliver larger aggregate access gains",
      subtitle = "One selected Sunday route per city; both strategies add the same 10% of Sunday revenue bus-hours",
      x = NULL, y = "Gain in population-weighted mean access (%)",
      caption = "Model comparison using exchange transfers and a fixed weekday destination base.\nSelected boosts add no coverage or structural redundancy; all-DA access Gini increases in each city.") +
    theme_minimal(base_size = 12) + theme(legend.position = "bottom", plot.caption = element_text(hjust = 0), panel.grid.minor = element_blank())
  dir.create("figures/equity", recursive = TRUE, showWarnings = FALSE)
  ggsave("figures/equity/sunday_improvement_comparison.png", plot, width = 12, height = 5.5, dpi = 180, bg = "white")
}
cat("Integrated findings written to report/integrated_findings.md\n")
