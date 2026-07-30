## ============================================================================
## Spatial-extension spike — NATIVE R baseline for all six technical questions.
## Reproducible (seeded). Native results are the reference the WASM app must
## match (as Phase 0 did for standard/ME). NO application code — spike only.
## ============================================================================
suppressPackageStartupMessages({library(emdi); library(spdep)})
options(width = 120)
set.seed(2024)

cat("emdi", as.character(packageVersion("emdi")),
    "| spdep", as.character(packageVersion("spdep")), "\n\n")

coords <- read.csv("docs/spatial-spike/data/coordonnees_rgph2019_359.csv",
                   fileEncoding = "UTF-8-BOM", stringsAsFactors = FALSE)
m <- nrow(coords)
xy <- as.matrix(coords[, c("longitude", "latitude")])

## ---------------------------------------------------------------------------
## D1 — W matrix from coordinates via spdep (k-nearest-neighbours, k=5),
## row-standardised. Also a distance-band alternative for the record.
## ---------------------------------------------------------------------------
cat("===== D1: W-matrix construction (spdep) =====\n")
t <- system.time({
  knn  <- spdep::knearneigh(xy, k = 5, longlat = TRUE)   # great-circle knn
  nb   <- spdep::knn2nb(knn)
  W    <- spdep::nb2mat(nb, style = "W", zero.policy = TRUE)  # row-standardised
})
cat("knearneigh/knn2nb/nb2mat OK. dim(W) =", paste(dim(W), collapse=" x "),
    "| row sums all ~1:", isTRUE(all.equal(unname(rowSums(W)), rep(1, m))),
    "| build time", round(t[["elapsed"]],3), "s\n")
listw <- spdep::nb2listw(nb, style = "W", zero.policy = TRUE)  # for Moran's I

## ---------------------------------------------------------------------------
## Simulate a seeded, plausible dataset with SPATIAL random-effect structure,
## so SEBLUP is genuinely exercised. m=359 domains, 2 auxiliaries, plus
## auxiliary sampling-variance columns for the ME arm.
## ---------------------------------------------------------------------------
x1 <- rnorm(m, 10, 3)
x2 <- rnorm(m, 5, 2)
rho_true <- 0.6
Iar <- diag(m) - rho_true * W
u   <- as.numeric(solve(Iar) %*% rnorm(m, 0, sqrt(2)))     # SAR-correlated effect
direct_var <- runif(m, 0.5, 2.0)                            # sampling variances
e   <- rnorm(m, 0, sqrt(direct_var))
direct_est <- 20 + 1.5 * x1 - 0.8 * x2 + u + e
## auxiliary sampling variances (for ME / Ybarra-Lohr arm)
x1_var <- runif(m, 0.2, 1.0)
x2_var <- runif(m, 0.1, 0.6)

dat <- data.frame(
  domain_id = coords$code_commune,
  direct_est = direct_est, direct_var = direct_var,
  x1 = x1, x2 = x2, x1_var = x1_var, x2_var = x2_var,
  stringsAsFactors = FALSE
)

## ---------------------------------------------------------------------------
## Baseline standard FH (sanity anchor)
## ---------------------------------------------------------------------------
cat("\n===== Baseline: standard FH (correlation='no') =====\n")
fh_std <- emdi::fh(fixed = direct_est ~ x1 + x2, vardir = "direct_var",
                   combined_data = dat, domains = "domain_id",
                   method = "reml", MSE = TRUE, mse_type = "analytical")
cat("std FH coefs:\n"); print(round(fh_std$model$coefficients, 4))

## ---------------------------------------------------------------------------
## D2 — SEBLUP: correlation='spatial' + corMatrix=W, 359 domains, timed.
## ---------------------------------------------------------------------------
cat("\n===== D2: SEBLUP (correlation='spatial', corMatrix=W) =====\n")
d2 <- tryCatch({
  tt <- system.time(
    fh_sp <- emdi::fh(fixed = direct_est ~ x1 + x2, vardir = "direct_var",
                      combined_data = dat, domains = "domain_id",
                      method = "reml", correlation = "spatial", corMatrix = W,
                      MSE = TRUE, mse_type = "analytical")
  )
  cat("SEBLUP fit OK | time", round(tt[["elapsed"]],2), "s\n")
  cat("coefs:\n"); print(round(fh_sp$model$coefficients, 4))
  cat("variance/correlation params (model$variance):\n"); print(fh_sp$model$variance)
  cat("names(fh_sp$model):\n"); print(names(fh_sp$model))
  fh_sp
}, error = function(e) { cat("SEBLUP ERROR:", conditionMessage(e), "\n"); NULL })

## Native-vs-WASM comparison anchor: dump SEBLUP coefs to a file
if (!is.null(d2)) {
  saveRDS(list(coefs = d2$model$coefficients, variance = d2$model$variance),
          "docs/spatial-spike/seblup_native_ref.rds")
}

## ---------------------------------------------------------------------------
## D3 — THE DECISIVE TEST: method='me' AND correlation='spatial' together.
## Build the Ci array per A5.2 (p+1 x p+1 x m, intercept padded at [1,1,i]).
## ---------------------------------------------------------------------------
cat("\n===== D3: COMBINED SEBLUP+ME (method='me' + correlation='spatial') =====\n")
p <- 2
Ci <- array(0, dim = c(p + 1, p + 1, m))
for (i in seq_len(m)) {
  Ci[1, 1, i] <- 0                 # intercept: no measurement error
  Ci[2, 2, i] <- dat$x1_var[i]
  Ci[3, 3, i] <- dat$x2_var[i]
}
cat("Ci dim =", paste(dim(Ci), collapse=" x "), "(expect 3 x 3 x 359)\n")

## D3a — ME alone (confirm the ME arm itself works on this data)
cat("\n-- D3a: ME alone (method='me', correlation='no') --\n")
me_alone <- tryCatch({
  fh_me <- emdi::fh(fixed = direct_est ~ x1 + x2, vardir = "direct_var",
                    combined_data = dat, domains = "domain_id",
                    method = "me", Ci = Ci, MSE = TRUE)
  cat("ME-alone OK. coefs:\n"); print(round(fh_me$model$coefficients, 4))
  fh_me
}, error = function(e){ cat("ME-alone ERROR:", conditionMessage(e), "\n"); NULL })

## D3b — the combination
cat("\n-- D3b: COMBINED method='me' + correlation='spatial' + Ci + corMatrix --\n")
combined <- tryCatch({
  fh_comb <- emdi::fh(fixed = direct_est ~ x1 + x2, vardir = "direct_var",
                      combined_data = dat, domains = "domain_id",
                      method = "me", correlation = "spatial",
                      corMatrix = W, Ci = Ci, MSE = TRUE)
  cat(">>> COMBINED RETURNED A FIT (no error). Inspecting which structures took effect...\n")
  cat("method recorded:", fh_comb$method$method, "\n")
  cat("correlation recorded:", tryCatch(fh_comb$model$correlation, error=function(e) "<none>"), "\n")
  cat("names(model):\n"); print(names(fh_comb$model))
  cat("variance:\n"); print(fh_comb$model$variance)
  cat("coefs:\n"); print(round(fh_comb$model$coefficients, 4))
  fh_comb
}, error = function(e){
  cat(">>> COMBINED ERRORED (verbatim message):\n    ", conditionMessage(e), "\n")
  NULL
})

## ---------------------------------------------------------------------------
## D4 — Out-of-sample EBLUP + MSE for the SPATIAL model.
## Set 40 communes' direct_est (and direct_var) to NA; auxiliaries kept.
## ---------------------------------------------------------------------------
cat("\n===== D4: Out-of-sample for the spatial model =====\n")
dat_oos <- dat
oos_idx <- sort(sample(seq_len(m), 40))
dat_oos$direct_est[oos_idx] <- NA
dat_oos$direct_var[oos_idx] <- NA
cat(length(oos_idx), "of", m, "domains set out-of-sample.\n")

## D4a — analytical MSE for spatial + OOS
cat("\n-- D4a: spatial, mse_type='analytical', with OOS --\n")
d4a <- tryCatch({
  tt <- system.time(
    fh_sp_oos <- emdi::fh(fixed = direct_est ~ x1 + x2, vardir = "direct_var",
                          combined_data = dat_oos, domains = "domain_id",
                          method = "reml", correlation = "spatial", corMatrix = W,
                          MSE = TRUE, mse_type = "analytical")
  )
  ind <- fh_sp_oos$ind
  cat("fit OK, time", round(tt[["elapsed"]],2), "s | ind rows:", nrow(ind), "\n")
  cat("columns of $ind:", paste(names(ind), collapse=", "), "\n")
  cat("OOS rows have FH estimate non-NA:",
      all(!is.na(ind$FH[ind$Out == 1])), "| OOS MSE non-NA:",
      all(!is.na(fh_sp_oos$MSE$FH[fh_sp_oos$MSE$Out == 1])), "\n")
  fh_sp_oos
}, error = function(e){ cat("D4a ERROR:", conditionMessage(e), "\n"); NULL })

## D4b — spatial bootstrap MSE with OOS, TIMED (the cost question)
cat("\n-- D4b: spatial, mse_type='spatialparametric' (bootstrap), TIMED --\n")
d4b <- tryCatch({
  tt <- system.time(
    fh_sp_boot <- emdi::fh(fixed = direct_est ~ x1 + x2, vardir = "direct_var",
                           combined_data = dat_oos, domains = "domain_id",
                           method = "reml", correlation = "spatial", corMatrix = W,
                           MSE = TRUE, mse_type = "spatialparametric", B = c(50, 0),
                           seed = 123)
  )
  cat("bootstrap MSE (B=50) OK | time", round(tt[["elapsed"]],2), "s\n")
  cat("OOS MSE non-NA:", all(!is.na(fh_sp_boot$MSE$FH[fh_sp_boot$MSE$Out == 1])), "\n")
  tt[["elapsed"]]
}, error = function(e){ cat("D4b ERROR:", conditionMessage(e), "\n"); NA })

## ---------------------------------------------------------------------------
## D5 — Moran's I on direct estimates and on model residuals.
## ---------------------------------------------------------------------------
cat("\n===== D5: Moran's I diagnostic =====\n")
d5 <- tryCatch({
  mt_direct <- spdep::moran.test(dat$direct_est, listw, zero.policy = TRUE)
  cat("Moran I (direct):", round(mt_direct$estimate[["Moran I statistic"]],4),
      "p =", format.pval(mt_direct$p.value), "\n")
  if (!is.null(d2)) {
    resid_reg <- dat$direct_est - as.numeric(model.matrix(~ x1 + x2, dat) %*% d2$model$coefficients$coefficients)
    mt_resid <- spdep::moran.test(resid_reg, listw, zero.policy = TRUE)
    cat("Moran I (regression residuals):", round(mt_resid$estimate[["Moran I statistic"]],4),
        "p =", format.pval(mt_resid$p.value), "\n")
  }
  TRUE
}, error = function(e){ cat("D5 ERROR:", conditionMessage(e), "\n"); FALSE })

## ---------------------------------------------------------------------------
## D6 — what fit criteria does emdi expose for the spatial fit?
## ---------------------------------------------------------------------------
cat("\n===== D6: selection criteria on the spatial fit =====\n")
if (!is.null(d2)) {
  cat("names(d2$model):\n"); print(names(d2$model))
  cat("d2$model$model_select (if any):\n"); print(d2$model$model_select)
  cat("try summary()...\n")
  print(tryCatch(d2$model$model_select, error=function(e) "none"))
}
cat("\nFor contrast, standard FH model_select:\n")
print(tryCatch(fh_std$model$model_select, error=function(e) "none"))

cat("\n===== SPIKE NATIVE RUN COMPLETE =====\n")
