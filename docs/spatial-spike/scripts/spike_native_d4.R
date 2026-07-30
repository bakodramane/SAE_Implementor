## D4 follow-up (corrected arg names) + ME-jackknife confirmation.
suppressPackageStartupMessages({library(emdi); library(spdep)})
options(width = 120); set.seed(2024)

coords <- read.csv("docs/spatial-spike/data/coordonnees_rgph2019_359.csv",
                   fileEncoding = "UTF-8-BOM", stringsAsFactors = FALSE)
m <- nrow(coords); xy <- as.matrix(coords[, c("longitude","latitude")])
knn <- spdep::knearneigh(xy, k = 5, longlat = TRUE)
nb  <- spdep::knn2nb(knn)
W   <- spdep::nb2mat(nb, style = "W", zero.policy = TRUE)

x1 <- rnorm(m,10,3); x2 <- rnorm(m,5,2)
Iar <- diag(m) - 0.6 * W
u <- as.numeric(solve(Iar) %*% rnorm(m,0,sqrt(2)))
direct_var <- runif(m,0.5,2.0); e <- rnorm(m,0,sqrt(direct_var))
direct_est <- 20 + 1.5*x1 - 0.8*x2 + u + e
x1_var <- runif(m,0.2,1.0); x2_var <- runif(m,0.1,0.6)
dat <- data.frame(domain_id=coords$code_commune, direct_est, direct_var,
                  x1,x2,x1_var,x2_var, stringsAsFactors=FALSE)

## --- Confirm ME alone works with mse_type='jackknife' (benign arg fix) ---
cat("===== ME alone, mse_type='jackknife' =====\n")
p <- 2; Ci <- array(0, dim=c(p+1,p+1,m))
for (i in seq_len(m)) { Ci[2,2,i] <- dat$x1_var[i]; Ci[3,3,i] <- dat$x2_var[i] }
me_t <- system.time(
  fh_me <- emdi::fh(direct_est ~ x1 + x2, "direct_var", dat, "domain_id",
                    method="me", Ci=Ci, MSE=TRUE, mse_type="jackknife")
)
cat("ME-alone OK | time", round(me_t[["elapsed"]],2), "s | coefs:\n")
print(round(fh_me$model$coefficients,4))

## --- D4 OOS for spatial: subset W to IN-SAMPLE areas per emdi's requirement ---
cat("\n===== D4: spatial + OOS, W subset to in-sample =====\n")
oos_idx <- sort(sample(seq_len(m), 40))
in_idx  <- setdiff(seq_len(m), oos_idx)
dat_oos <- dat; dat_oos$direct_est[oos_idx] <- NA; dat_oos$direct_var[oos_idx] <- NA
## Reorder so in-sample rows come first, then OOS; W subset+restandardised to in-sample.
dat_ord <- rbind(dat_oos[in_idx, ], dat_oos[oos_idx, ])
W_in <- W[in_idx, in_idx]
W_in <- W_in / pmax(rowSums(W_in), .Machine$double.eps)   # row-restandardise
cat("in-sample:", length(in_idx), "| OOS:", length(oos_idx),
    "| dim(W_in):", paste(dim(W_in), collapse=" x "), "\n")

cat("\n-- D4a: analytical MSE, spatial, OOS --\n")
d4a <- tryCatch({
  tt <- system.time(
    f <- emdi::fh(direct_est ~ x1 + x2, "direct_var", dat_ord, "domain_id",
                  method="reml", correlation="spatial", corMatrix=W_in,
                  MSE=TRUE, mse_type="analytical")
  )
  cat("FIT OK | time", round(tt[["elapsed"]],2), "s\n")
  cat("columns of $ind:", paste(names(f$ind), collapse=", "), "\n")
  n_oos_est  <- sum(!is.na(f$ind$FH[f$ind$Out == 1]))
  n_oos_mse  <- sum(!is.na(f$MSE$FH[f$MSE$Out == 1]))
  cat("OOS domains:", sum(f$ind$Out==1),
      "| OOS with non-NA EBLUP:", n_oos_est,
      "| OOS with non-NA MSE:", n_oos_mse, "\n")
  f
}, error=function(e){ cat("D4a ERROR:", conditionMessage(e), "\n"); NULL })

cat("\n-- D4b: spatial bootstrap MSE (mse_type='spatialparboot', B=50), TIMED --\n")
d4b <- tryCatch({
  tt <- system.time(
    f <- emdi::fh(direct_est ~ x1 + x2, "direct_var", dat_ord, "domain_id",
                  method="reml", correlation="spatial", corMatrix=W_in,
                  MSE=TRUE, mse_type="spatialparboot", B=c(50,0), seed=123)
  )
  cat("BOOTSTRAP MSE OK | time", round(tt[["elapsed"]],2), "s (B=50)\n")
  cat("OOS with non-NA MSE:", sum(!is.na(f$MSE$FH[f$MSE$Out==1])), "\n")
  tt[["elapsed"]]
}, error=function(e){ cat("D4b ERROR:", conditionMessage(e), "\n"); NA })

## --- Does the spatial fit even produce OOS EBLUPs distinct from synthetic Xb? ---
if (!is.null(d4a)) {
  cat("\n-- D4c: are OOS EBLUPs spatial or purely synthetic (Xb)? --\n")
  b <- d4a$model$coefficients$coefficients
  oos_rows <- which(d4a$ind$Out == 1)
  X_oos <- cbind(1, dat_ord$x1, dat_ord$x2)[oos_rows, ]
  synth <- as.numeric(X_oos %*% b)
  eblup_oos <- d4a$ind$FH[oos_rows]
  cat("max |EBLUP_oos - Xb_oos| =", round(max(abs(eblup_oos - synth)), 6),
      "\n(≈0 ⇒ OOS predictions are purely synthetic regression, no spatial borrowing)\n")
}
cat("\n===== D4 FOLLOW-UP COMPLETE =====\n")
