# =============================================================================
# SPATIAL-EXTENSION FEASIBILITY SPIKE — WASM verification app.
#
# This is a SPIKE, not application code (CLAUDE.md A2 phase discipline): its
# sole job is to run the spatial-extension feasibility tests under the ACTUAL
# shinylive/WebAssembly build and report what happens, mirroring the Phase 0
# spike. It is exported with shinylive::export() and driven in a browser; the
# native-R answers live in docs/spatial-spike/NATIVE-BASELINE.md and are
# embedded below as the reference for the WASM-vs-native identity check.
#
# Nothing here belongs in the eventual R/ tree.
# =============================================================================
library(shiny)
suppressPackageStartupMessages({library(emdi); library(spdep)})

# --- Native reference (from docs/spatial-spike/NATIVE-BASELINE.md, seed 2024) -
# SEBLUP coefficients and spatial parameters computed in native R 4.5.0 with
# emdi 2.2.2 / spdep 1.3.10. The WASM run must reproduce these to confirm the
# spatial estimator is bit-faithful under WebAssembly, as Phase 0 required for
# the standard and ME estimators.
NATIVE_SEBLUP <- list(
  intercept = 19.7461, x1 = 1.5006, x2 = -0.7883,
  correlation = 0.5409215, variance = 1.904824
)

# --- Deterministic data build, identical to the native baseline script -------
build_data <- function() {
  set.seed(2024)
  co <- utils::read.csv("coords_359.csv", stringsAsFactors = FALSE)
  m  <- nrow(co)
  xy <- as.matrix(co[, c("longitude", "latitude")])
  knn <- spdep::knearneigh(xy, k = 5, longlat = TRUE)
  nb  <- spdep::knn2nb(knn)
  W   <- spdep::nb2mat(nb, style = "W", zero.policy = TRUE)
  listw <- spdep::nb2listw(nb, style = "W", zero.policy = TRUE)

  x1 <- rnorm(m, 10, 3); x2 <- rnorm(m, 5, 2)
  Iar <- diag(m) - 0.6 * W
  u <- as.numeric(solve(Iar) %*% rnorm(m, 0, sqrt(2)))
  direct_var <- runif(m, 0.5, 2.0)
  e <- rnorm(m, 0, sqrt(direct_var))
  direct_est <- 20 + 1.5 * x1 - 0.8 * x2 + u + e
  x1_var <- runif(m, 0.2, 1.0); x2_var <- runif(m, 0.1, 0.6)
  dat <- data.frame(domain_id = co$code_commune, direct_est, direct_var,
                    x1, x2, x1_var, x2_var, stringsAsFactors = FALSE)
  list(dat = dat, W = W, listw = listw, m = m)
}

ui <- fluidPage(
  tags$h3("Spatial-extension spike — WebAssembly verification"),
  tags$p("Each button runs one feasibility test under the actual WASM build and prints the result and timing. Native-R answers are in NATIVE-BASELINE.md."),
  verbatimTextOutput("env"),
  tags$hr(),
  actionButton("d1", "D1: build W (spdep)"),
  actionButton("d2", "D2: fit SEBLUP (+ native identity check)"),
  actionButton("d3", "D3: attempt SEBLUP+ME (decisive)"),
  actionButton("d5", "D5: Moran's I"),
  actionButton("d4a", "D4a: spatial OOS, analytical MSE"),
  actionButton("d4b", "D4b: spatial OOS, bootstrap MSE (SLOW)"),
  tags$hr(),
  verbatimTextOutput("out")
)

server <- function(input, output, session) {
  rv <- reactiveValues(txt = "Ready. Click a test.", built = NULL)

  output$env <- renderText({
    paste0("webR: ", R.version.string,
           " | emdi ", as.character(packageVersion("emdi")),
           " | spdep ", as.character(packageVersion("spdep")))
  })
  output$out <- renderText(rv$txt)

  ensure <- function() {
    if (is.null(rv$built)) {
      t <- system.time(rv$built <- build_data())
      attr(rv$built, "build_secs") <- round(t[["elapsed"]], 2)
    }
    rv$built
  }

  observeEvent(input$d1, {
    withProgress(message = "D1: building W under WASM...", {
      t <- system.time(b <- ensure())
      W <- b$W
      rv$txt <- paste0(
        "D1 — W-matrix construction under WASM\n",
        "knearneigh + knn2nb + nb2mat: OK\n",
        "dim(W) = ", paste(dim(W), collapse = " x "),
        " | row sums all approx 1: ", isTRUE(all.equal(unname(rowSums(W)), rep(1, b$m))),
        "\nbuild time (incl. data + W): ", round(t[["elapsed"]], 2), " s")
    })
  })

  observeEvent(input$d2, {
    withProgress(message = "D2: fitting SEBLUP under WASM...", {
      b <- ensure()
      tt <- system.time(
        f <- emdi::fh(direct_est ~ x1 + x2, "direct_var", b$dat, "domain_id",
                      method = "reml", correlation = "spatial", corMatrix = b$W,
                      MSE = TRUE, mse_type = "analytical")
      )
      co <- f$model$coefficients$coefficients
      vv <- f$model$variance
      dmax <- max(abs(c(co[1] - NATIVE_SEBLUP$intercept,
                        co[2] - NATIVE_SEBLUP$x1,
                        co[3] - NATIVE_SEBLUP$x2)))
      rv$txt <- paste0(
        "D2 — SEBLUP under WASM\n",
        "fit time: ", round(tt[["elapsed"]], 2), " s\n",
        sprintf("coefs (WASM):  (Int) %.4f  x1 %.4f  x2 %.4f\n", co[1], co[2], co[3]),
        sprintf("coefs (native): (Int) %.4f  x1 %.4f  x2 %.4f\n",
                NATIVE_SEBLUP$intercept, NATIVE_SEBLUP$x1, NATIVE_SEBLUP$x2),
        sprintf("max |WASM - native| coef diff: %.3e\n", dmax),
        sprintf("spatial correlation (WASM): %.7f  (native %.7f)\n",
                vv[1, "correlation"], NATIVE_SEBLUP$correlation),
        sprintf("variance (WASM): %.6f  (native %.6f)\n",
                vv[1, "variance"], NATIVE_SEBLUP$variance),
        "model_select (fit criteria emdi exposes for spatial): ",
        paste(names(f$model$model_select), collapse = ", "))
    })
  })

  observeEvent(input$d3, {
    withProgress(message = "D3: attempting combined SEBLUP+ME...", {
      b <- ensure(); m <- b$m
      Ci <- array(0, dim = c(3, 3, m))
      for (i in seq_len(m)) { Ci[2,2,i] <- b$dat$x1_var[i]; Ci[3,3,i] <- b$dat$x2_var[i] }
      msg <- tryCatch({
        emdi::fh(direct_est ~ x1 + x2, "direct_var", b$dat, "domain_id",
                 method = "me", correlation = "spatial", corMatrix = b$W,
                 Ci = Ci, MSE = TRUE)
        "UNEXPECTED: combined fit returned WITHOUT error (investigate!)"
      }, error = function(e) paste0("emdi refused the combination (verbatim):\n    ",
                                    conditionMessage(e)))
      rv$txt <- paste0("D3 — combined SEBLUP+ME under WASM (DECISIVE)\n", msg)
    })
  })

  observeEvent(input$d5, {
    withProgress(message = "D5: Moran's I...", {
      b <- ensure()
      mt <- spdep::moran.test(b$dat$direct_est, b$listw, zero.policy = TRUE)
      rv$txt <- paste0(
        "D5 — Moran's I under WASM\n",
        "spdep::moran.test OK\n",
        sprintf("Moran I (direct estimates): %.4f  p = %s",
                mt$estimate[["Moran I statistic"]], format.pval(mt$p.value)))
    })
  })

  observeEvent(input$d4a, {
    withProgress(message = "D4a: spatial OOS analytical MSE...", {
      b <- ensure(); m <- b$m
      set.seed(2024); oos <- sort(sample(seq_len(m), 40)); ins <- setdiff(seq_len(m), oos)
      d <- b$dat; d$direct_est[oos] <- NA; d$direct_var[oos] <- NA
      dord <- rbind(d[ins, ], d[oos, ])
      Win <- b$W[ins, ins]; Win <- Win / pmax(rowSums(Win), .Machine$double.eps)
      tt <- system.time(
        f <- emdi::fh(direct_est ~ x1 + x2, "direct_var", dord, "domain_id",
                      method = "reml", correlation = "spatial", corMatrix = Win,
                      MSE = TRUE, mse_type = "analytical")
      )
      b_ <- f$model$coefficients$coefficients
      oros <- which(f$ind$Out == 1)
      Xo <- cbind(1, dord$x1, dord$x2)[oros, ]
      synth <- as.numeric(Xo %*% b_)
      dsyn <- max(abs(f$ind$FH[oros] - synth))
      rv$txt <- paste0(
        "D4a — spatial + OOS, analytical MSE, under WASM\n",
        "fit time: ", round(tt[["elapsed"]], 2), " s\n",
        "OOS domains: ", sum(f$ind$Out == 1),
        " | OOS with non-NA EBLUP: ", sum(!is.na(f$ind$FH[f$ind$Out == 1])),
        " | OOS with non-NA MSE: ", sum(!is.na(f$MSE$FH[f$MSE$Out == 1])), "\n",
        sprintf("max |OOS EBLUP - synthetic Xb| = %.3e  (0 => OOS is purely synthetic)", dsyn))
    })
  })

  observeEvent(input$d4b, {
    withProgress(message = "D4b: spatial bootstrap MSE (slow)...", {
      b <- ensure(); m <- b$m
      set.seed(2024); oos <- sort(sample(seq_len(m), 40)); ins <- setdiff(seq_len(m), oos)
      d <- b$dat; d$direct_est[oos] <- NA; d$direct_var[oos] <- NA
      dord <- rbind(d[ins, ], d[oos, ])
      Win <- b$W[ins, ins]; Win <- Win / pmax(rowSums(Win), .Machine$double.eps)
      tt <- system.time(
        f <- emdi::fh(direct_est ~ x1 + x2, "direct_var", dord, "domain_id",
                      method = "reml", correlation = "spatial", corMatrix = Win,
                      MSE = TRUE, mse_type = "spatialparboot", B = c(50, 0), seed = 123)
      )
      rv$txt <- paste0(
        "D4b — spatial + OOS, parametric bootstrap MSE (B=50), under WASM\n",
        "fit+bootstrap time: ", round(tt[["elapsed"]], 2), " s\n",
        "OOS with non-NA MSE: ", sum(!is.na(f$MSE$FH[f$MSE$Out == 1])),
        "  (emdi does not implement OOS MSE for the spatial model)")
    })
  })
}

shinyApp(ui, server)
