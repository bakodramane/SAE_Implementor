# Loads the application's dependencies and R/ source files into the test
# environment before any test file runs, mirroring what app.R does. This is
# not a package (no DESCRIPTION/NAMESPACE), so source() stands in for
# library() for the app's own code. testthat runs every setup*.R file first,
# automatically.

library(shiny)
library(bslib)
library(shiny.i18n)

app_root <- testthat::test_path("..", "..")
for (module_file in list.files(file.path(app_root, "R"), pattern = "\\.R$", full.names = TRUE)) {
  source(module_file, local = FALSE)
}
