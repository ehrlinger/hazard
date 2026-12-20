# Generates tests/hzr.J49.X1.dta: simulated start/stop data for the #49
# regression job (CONSERVE, all shapes fixed, covariates, LCENSOR start times).
# Synthetic; no patient data. Run from tests/: Rscript hzr.J49.X1.R
set.seed(4949)
n <- 400
X1 <- rbinom(n, 1, 0.4); X2 <- rnorm(n)
# true hazard: early decaying piece + constant, covariate effects
h <- function(t, i) exp(-1 + 0.6*X1[i] + 0.4*X2[i]) * exp(-t/0.5) + exp(-2.5 + 0.5*X1[i])
draw <- function(i, s) { # inverse-transform by small steps from entry time s
  t <- s; u <- -log(runif(1)); H <- 0; dt <- 0.005
  while (H < u && t < 12) { H <- H + h(t + dt/2, i)*dt; t <- t + dt }
  t }
START <- ifelse(runif(n) < 0.5, 0, runif(n, 0.2, 2))
T  <- vapply(seq_len(n), function(i) draw(i, START[i]), 0)
C  <- START + runif(n, 1, 10)
STOP <- pmin(T, C); DEAD <- as.numeric(T <= C); CENS <- 1 - DEAD
d <- data.frame(STOP, DEAD, CENS, START, X1, X2)
haven::write_xpt(d, "hzr.J49.X1.dta", version = 5, name = "HZRCALL")
