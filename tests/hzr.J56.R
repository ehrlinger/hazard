# Generates the tests/hzr.J56.X*.dta fixtures for the WEIGHT regression jobs
# (#56). Synthetic; no patient data. Run from tests/: Rscript hzr.J56.R
#
# X1  event probe, weighted        constant hazard, closed form
# X2  event probe, control         same rows, no WEIGHT statement
# X3  interval probe, weighted     constant hazard, ICENSOR rows
# X4  interval probe, control      same rows, no WEIGHT statement
# X5  non-constant hazard: an early phase with every shape fixed plus a
#     constant phase, covariate X1 in both, exact, interval-censored and
#     right-censored rows, every weight nonzero. With every shape
#     fixed, DCOVAR takes the analytic Hessian (d2lcon/setdll), and the
#     interval term's dH/dt structure varies with time.
#
# Production HAZARD 4.3.0 output for X1-X4, measured 2026-12-20 on the
# production SAS server by running the same rows through %HAZARD
# (`sas -set TMPDIR /saswork`); the listing printed
# "Procedure HAZARD (C-Version 4.3.0)". A constant hazard with one scale
# parameter is solved in closed form, so iteration 0 and the end coincide.
#
#   job  C0 = ln(muC)  Std error  Log likelihood
#   X1   -0.693147     0.4472136   -8.46574
#   X2   -1.60944      0.7071068   -5.21888
#   X3   -1.02962      0.4472136  -10.1481
#   X4   -1.94591      0.7071068   -5.89182
#
# Before #56 this source gave X1 -1.09861 / -10.4931 and X3 -1.56862 /
# -12.8431. X5 was run through production 4.3.0 on 2026-12-20 and matches
# hzr.J56.X5.lst exactly (log likelihood -624.357; estimates, SEs, Z, p).
#
# The hzr.J56.X*.lst listings are this build's output.
xpt <- function(d, ix) haven::write_xpt(d, sprintf("hzr.J56.%s.dta", ix),
                                         version = 5, name = "HZRCALL")

ev <- data.frame(T = c(1, 2, 3, 4), EV = c(1, 1, 0, 0), W = c(2, 3, 0.5, 0.5))
xpt(ev, "X1"); xpt(ev, "X2")

ic <- data.frame(T = c(2, 4, 3, 5), EV = 0, RC = c(0, 0, 1, 1),
                 IC = c(1, 1, 0, 0), CT = c(1, 3, 0, 0), W = c(2, 3, 0.5, 0.5))
xpt(ic, "X3"); xpt(ic, "X4")

set.seed(5656)
n  <- 300
X1 <- rbinom(n, 1, 0.5)
# true hazard: an early piece decaying from time 0 plus a constant, both
# shifted by X1
h  <- function(t, x) exp(-0.7 + 0.5 * x) * exp(-t / 0.4) + exp(-2.3 + 0.4 * x)
draw <- function(x) {
  t <- 0; u <- -log(runif(1)); H <- 0; dt <- 0.005
  while (H < u && t < 15) { H <- H + h(t + dt / 2, x) * dt; t <- t + dt }
  t
}
Tev  <- vapply(X1, draw, 0)
Ccen <- runif(n, 2, 12)
obs  <- pmin(Tev, Ccen)
died <- Tev <= Ccen
# a third of the deaths are seen only at a clinic visit: known to lie in
# (previous visit, this visit], with visits every 0.5 time units
visit <- died & runif(n) < 1 / 3
CT <- ifelse(visit, floor(obs / 0.5) * 0.5, 0)
T  <- ifelse(visit, CT + 0.5, obs)
EV <- as.numeric(died & !visit)
IC <- as.numeric(visit)
RC <- as.numeric(!died)
W  <- round(runif(n, 0.5, 2.5), 2)
xpt(data.frame(T, EV, RC, IC, CT, W, X1), "X5")
