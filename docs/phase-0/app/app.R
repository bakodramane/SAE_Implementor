# Phase 0 WebAssembly feasibility spike -- minimal Shiny app.
#
# This is NOT application code for SAE_Implementor. Its sole purpose is to
# exercise the estimation dependency chain (emdi -> spdep -> sf -> GDAL/GEOS/
# PROJ) so that shinylive::export() is forced to resolve those packages to
# WebAssembly binaries. If the chain cannot be compiled to Wasm, the export or
# the in-browser load will fail here, which is exactly what Phase 0 must learn.
#
# The app fits, on emdi's built-in aggregate dataset:
#   1. a standard Fay-Herriot model (auxiliaries known without error), and
#   2. a Fay-Herriot model with measurement error (Ybarra-Lohr, method = "me"),
# and prints the fitted coefficients so a human can confirm it genuinely ran.

library(shiny)
library(emdi)

fit_models <- function() {
  data("eusilcA_smpAgg", package = "emdi", envir = environment())

  # 1. Standard Fay-Herriot, REML (the project default per CLAUDE.md A5.1).
  fh_std <- fh(
    fixed         = Mean ~ Cash + MTMED,
    vardir        = "Var_Mean",
    combined_data = eusilcA_smpAgg,
    domains       = "Domain",
    method        = "reml",
    MSE           = TRUE
  )

  # 2. Fay-Herriot with measurement error (Ybarra-Lohr), reproducing emdi's
  #    documented Example 5. Ci is (p+1) x (p+1) x m with the intercept slot
  #    [1, 1, i] left at zero and the auxiliary variance placed at [2, 2, i].
  P <- 1
  M <- length(eusilcA_smpAgg$Mean)
  Ci_array <- array(data = 0, dim = c(P + 1, P + 1, M))
  for (i in seq_len(M)) {
    Ci_array[2, 2, i] <- eusilcA_smpAgg$Var_Cash[i]
  }
  # capture.output swallows emdi's per-domain jackknife progress ("domain =1"
  # ...), which webR otherwise routes to the browser console as stderr noise.
  invisible(utils::capture.output(
    fh_me <- fh(
      fixed         = Mean ~ Cash,
      vardir        = "Var_Mean",
      combined_data = eusilcA_smpAgg,
      domains       = "Domain",
      method        = "me",
      Ci            = Ci_array,
      MSE           = TRUE,
      mse_type      = "jackknife"
    )
  ))

  list(std = fh_std, me = fh_me, m = M)
}

ui <- fluidPage(
  titlePanel("SAE_Implementor -- Phase 0 Wasm spike"),
  p("Fits a standard Fay-Herriot model and a Fay-Herriot measurement-error",
    "model with emdi on a built-in dataset. If you can read fitted",
    "coefficients below, the full estimation dependency chain ran under",
    "WebAssembly."),
  verbatimTextOutput("env_info"),
  h3("1. Standard Fay-Herriot (REML)"),
  verbatimTextOutput("std_out"),
  h3("2. Fay-Herriot with measurement error (Ybarra-Lohr)"),
  verbatimTextOutput("me_out")
)

server <- function(input, output, session) {
  fits <- reactive({
    withProgress(message = "Fitting Fay-Herriot models...", value = 0.5, {
      fit_models()
    })
  })

  output$env_info <- renderText({
    paste0(
      "R version: ", R.version.string, "\n",
      "emdi version: ", as.character(packageVersion("emdi")), "\n",
      "Domains (m): ", fits()$m
    )
  })

  output$std_out <- renderPrint({
    f <- fits()$std
    cat("Fixed-effect coefficients:\n")
    print(f$model$coefficients)
    cat("\nEstimated random-effect variance (sigmau2): ",
        f$model$variance, "\n")
  })

  output$me_out <- renderPrint({
    f <- fits()$me
    cat("Fixed-effect coefficients:\n")
    print(f$model$coefficients)
    cat("\nEstimated random-effect variance (sigmau2): ",
        f$model$variance, "\n")
  })
}

shinyApp(ui, server)
