# Run from the project root: Rscript R/00_run_resilience_analysis.R
# Kaedyn's centrality, structural vulnerability, Sunday resilience and cross-city
# comparison. Needs the merged networks and baseline (R/00_run_network_baseline.R)
# and the Census accessibility outputs (R/03_census_accessibility.R). 07b needs sf.
# 06 recomputes all-pairs travel times thousands of times; the whole run takes about
# 30 minutes, almost all of it in 06.
# The R, platform and package versions of the run are written to
# data/processed/resilience_session_info.txt. Other versions or platforms can change
# results in the last few digits, which can reorder near-tied ranks.
if (basename(getwd()) == "R") setwd("..")
if (dir.exists(".R-library")) .libPaths(c(".R-library", .libPaths()))
for (script in c("R/05_centrality_metrics.R", "R/06_structural_vulnerability.R",
                 "R/07_sunday_resilience.R", "R/07b_sunday_accessibility.R", "R/07c_finalize_accessibility.R",
                 "R/08_cross_city_comparison.R", "R/08b_resilience_figures.R")) {
  cat("\nRunning", script, "\n")
  source(script, local = new.env())
}
source("R/lib/network_resilience.R")
write_session_info("data/processed/resilience_session_info.txt")
cat("\nVersions recorded in data/processed/resilience_session_info.txt\n")
