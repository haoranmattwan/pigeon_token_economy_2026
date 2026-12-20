# Token Accumulation and Reinforcer Demand in Pigeons

This study examined how response requirements, token-exchange prices, free tokens, and reinforcement magnitude affected pigeons’ token accumulation and demand for food.

Wan, H., Tan, L., & Hackenberg, T. D. (2026). [Behavioral economic analysis of pigeons’ token accumulation and reinforcer demand in a laboratory-based token economy](https://doi.org/10.1002/jeab.70095). *Journal of the Experimental Analysis of Behavior, 125*(2), e70095.

## Analysis

The [R script](Analysis/Analysis.R) fits Bayesian multilevel binomial and negative binomial regression models.

Download [Data_PigeonEcon.xlsx](https://osf.io/download/2pc3g/) from [OSF](https://osf.io/a7523/) and save it in `Analysis/` without changing the row order.

Install `readxl`, `dplyr`, `brms`, and `posterior`. The script uses [CmdStanR and CmdStan](https://mc-stan.org/cmdstanr/) when configured and [RStan](https://mc-stan.org/rstan/) otherwise. Both require a C++ toolchain.

Run this command from the project folder.

```sh
Rscript Analysis/Analysis.R
```

[R package versions](renv.lock) · The [MIT license](LICENSE) applies to the code.
