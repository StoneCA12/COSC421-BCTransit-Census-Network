# Complete Emmanuel's RQ2/RQ3/RQ5 workstream from the repository root.
# No raw Census downloads or network rebuilds are required.
if (basename(getwd()) == "R") setwd("..")
for (script in c("R/07c_finalize_accessibility.R", "R/09_income_accessibility.R", "R/10_sunday_improvements.R",
                 "R/11_integrate_findings.R")) {
  source(script, local = new.env(parent = globalenv()))
}
