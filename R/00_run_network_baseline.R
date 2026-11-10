# Run from the project root: Rscript R/00_run_network_baseline.R
if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
for (script in c("R/01_build_stop_networks.R", "R/01b_merge_stops.R",
                 "R/02_plot_networks.R", "R/04_baseline_metrics.R")) {
  cat("\nRunning", script, "\n")
  source(script)
}
