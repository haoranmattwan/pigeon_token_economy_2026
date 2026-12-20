# Preliminaries ---------------------------------------------------------------

library(readxl)
library(dplyr)
library(brms)

analysis_dir <- if (file.exists("Analysis/Analysis.R")) "Analysis" else "."
data_file <- file.path(analysis_dir, "Data_PigeonEcon.xlsx")
if (!file.exists(data_file)) {
  stop("Download Data_PigeonEcon.xlsx from https://osf.io/a7523/ and save it in Analysis/.",
       call. = FALSE)
}

use_cmdstan <- requireNamespace("cmdstanr", quietly = TRUE) &&
  !is.null(tryCatch(cmdstanr::cmdstan_version(), error = function(e) NULL))
backend <- if (use_cmdstan) "cmdstanr" else "rstan"

# Data Preparation ------------------------------------------------------------

dat <- read_excel(data_file, sheet = "Data", col_types = c("text", "text", rep("numeric", 23)))
stopifnot(
  nrow(dat) == 6958, !anyNA(dat),
  all(dat$Phase %in% c("1", "1 | 2", "2", "3", "4", "4 | 5", "5")),
  all(dat$TrialNum >= 0), all(dat$TokAcc %in% 0:60), all(dat$TotalRft >= 0)
)

# Session boundaries in the original row order
# Some sessions begin at trial 1 without a trial-0 row.
dat <- dat |>
  mutate(Subject = factor(sub("R$", "", Pigeon)),
         Replication = grepl("R$", Pigeon),
         Start = Pigeon != lag(Pigeon) | TrialNum <= lag(TrialNum) |
           (TrialNum == 1 & TotTokProdResp != TokProdResp),
         Session = cumsum(coalesce(Start, TRUE)))

stopifnot(all(dat$TrialNum[dat$Session != lag(dat$Session, default = 0)] %in% 0:1),
          all(diff(dat$TrialNum)[diff(dat$Session) == 0] == 1))

exchanges <- dat |>
  filter(!Replication, TrialNum > 0)

sessions <- dat |>
  group_by(Session) |>
  slice_tail(n = 1) |>
  ungroup() |>
  filter(!Replication)

stopifnot(nlevels(dat$Subject) == 6, n_distinct(dat$Session) == 587,
          nrow(exchanges) == 5722, nrow(sessions) == 487)

by_phase <- function(data) {
  list(
    production = data |>
      filter(Phase %in% c("1", "1 | 2")) |>
      mutate(TokProdFR_c = (TokProdFR - 5) / sd(TokProdFR)),
    exchange = data |>
      filter(Phase %in% c("1 | 2", "2")) |>
      mutate(ExchProdFR_c = (ExchProdFR - 100) / sd(ExchProdFR)),
    price = data |>
      filter(Phase == "3") |>
      mutate(Price_c = (Price - 2) / sd(Price)),
    free = data |>
      filter(Phase %in% c("4", "4 | 5")) |>
      mutate(FreeToken_c = (FreeToken - 5) / sd(FreeToken)),
    magnitude = data |>
      filter(Phase %in% c("4 | 5", "5")) |>
      mutate(TokMag_c = (TokMag - 5) / sd(TokMag))
  )
}

acc <- by_phase(exchanges)
dem <- by_phase(sessions)

stopifnot(all(sapply(acc, nrow) == c(1723, 2627, 557, 926, 472)),
          all(sapply(dem, nrow) == c(93, 94, 90, 120, 120)),
          with(acc$free, all(TokProdResp == TokAcc - FreeToken)),
          with(dem$free, all(TotTokProdResp == TotalRft - TrialNum * FreeToken)))

# Multilevel Models -----------------------------------------------------------

control <- list(adapt_delta = .9999, max_treedepth = 15)
priors <- c(prior(cauchy(0, 10), class = Intercept),
            prior(cauchy(0, 5), class = b),
            prior(cauchy(0, 5), class = sd))

accumulation <- function(formula, data) {
  message(deparse1(formula))
  brm(formula, data = data, family = binomial(), prior = priors,
      iter = 4000, warmup = 2000, chains = 4, cores = getOption("mc.cores", 4),
      backend = backend, control = control, seed = 2026, refresh = 0)
}

demand <- function(formula, data, vary_shape = TRUE) {
  message(deparse1(formula))
  if (vary_shape) {
    formula <- bf(formula, shape ~ 1 + (1 | Subject))
    p <- c(priors, prior(cauchy(0, 5), class = Intercept, dpar = shape),
           prior(cauchy(0, 5), class = sd, dpar = shape))
  } else {
    p <- c(priors, prior(cauchy(0, 5), class = shape))
  }

  brm(formula, data = data, family = negbinomial(), prior = p,
      iter = 4000, warmup = 2000, chains = 4, cores = getOption("mc.cores", 4),
      backend = backend, control = control, seed = 2026, refresh = 0)
}

brm_summary <- function(fit) {
  draws <- posterior::as_draws_array(fit, variable = "^b_.*_c$", regex = TRUE)
  posterior::summarise_draws(draws, Estimate = median, Est.Error = sd,
                             pd = function(x) max(mean(x > 0), mean(x < 0)),
                             "rhat", "ess_bulk", "ess_tail") |>
    as.data.frame()
}

# Token Accumulation ----------------------------------------------------------

message("Token accumulation")

# Phases 1–3. Token production, exchange production, and token-exchange price
acc1 <- accumulation(TokAcc | trials(60) ~ TokProdFR_c + (1 + TokProdFR_c | Subject),
                     acc$production)
acc2 <- accumulation(TokAcc | trials(60) ~ ExchProdFR_c + (1 + ExchProdFR_c | Subject),
                     acc$exchange)
acc3 <- accumulation(TokAcc | trials(60) ~ Price_c + (1 + Price_c | Subject), acc$price)

# Phase 4. Total and earned tokens per exchange
acc4 <- accumulation(TokAcc | trials(60) ~ FreeToken_c + (1 + FreeToken_c | Subject),
                     acc$free)
acc4a <- accumulation(TokProdResp | trials(60) ~ FreeToken_c + (1 + FreeToken_c | Subject),
                      acc$free)

# Phase 5. Tokens and token-production responses per exchange
acc5 <- accumulation(TokAcc | trials(60) ~ TokMag_c + (1 + TokMag_c | Subject),
                     acc$magnitude)
acc5a <- accumulation(TokProdResp | trials(60) ~ TokMag_c + (1 + TokMag_c | Subject),
                      acc$magnitude)

print(rbind(Production = brm_summary(acc1), Exchange = brm_summary(acc2),
            Price = brm_summary(acc3), Free_total = brm_summary(acc4),
            Free_earned = brm_summary(acc4a), Magnitude_tokens = brm_summary(acc5),
            Magnitude_responses = brm_summary(acc5a)), digits = 4)

# Reinforcer Demand -----------------------------------------------------------

message("Reinforcer demand")

# Phases 1–3. Token production, exchange production, and token-exchange price
dem1 <- demand(TotalRft ~ TokProdFR_c + (1 + TokProdFR_c | Subject), dem$production)
dem2 <- demand(TotalRft ~ ExchProdFR_c + (1 + ExchProdFR_c | Subject), dem$exchange)
dem3 <- demand(TotalRft ~ Price_c + (1 + Price_c | Subject), dem$price)

# Phase 4. Total and earned food reinforcers per session
dem4 <- demand(TotalRft ~ FreeToken_c + (1 + FreeToken_c | Subject),
               dem$free, vary_shape = FALSE)
dem4a <- demand(TotTokProdResp ~ FreeToken_c + (1 + FreeToken_c | Subject),
                dem$free, vary_shape = FALSE)

# Phase 5. Food reinforcers and token-production responses per session
dem5 <- demand(TotalRft ~ TokMag_c + (1 + TokMag_c | Subject), dem$magnitude)
dem5a <- demand(TotTokProdResp ~ TokMag_c + (1 + TokMag_c | Subject), dem$magnitude)

print(rbind(Production = brm_summary(dem1), Exchange = brm_summary(dem2),
            Price = brm_summary(dem3), Free_total = brm_summary(dem4),
            Free_earned = brm_summary(dem4a), Magnitude_food = brm_summary(dem5),
            Magnitude_responses = brm_summary(dem5a)), digits = 4)
