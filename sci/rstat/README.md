# rstat

[English](README.md) | [繁體中文](README.tw.md)

A probability and statistics library implemented in Lean 4, with function names and parameters aligned as closely as possible with R's API. So far it includes descriptive statistics, `d/p/q/r` functions for many continuous and discrete distributions (normal, t, chi-squared, F, exponential, uniform, gamma, Beta, Weibull, logistic, Cauchy, binomial, Poisson, geometric, negative binomial), and `t.test` (one-sample, two-sample, Welch, equal-variance, paired, with three alternative hypotheses).

rstat depends on `tensor` (matrix operations, used by the forthcoming `lm`, PCA, etc.); the statistical data themselves are plain `Array Float`. For random numbers and sampling, see `Lib.Rng` in the `lib` package (PCG32, reproducible via `setSeed`). For feature scaling, see `Data.Scaler` in `data/` (`RStat.StandardScaler` remains as a compat alias).

## Requirements

- Lean **4.36.0** (specified in `lean-toolchain`; elan installs it automatically).

## Directory structure

```
sci/rstat/
├── lakefile.lean
├── lean-toolchain
├── RStat.lean                 # root module
├── RStat/
│   ├── Special.lean           # lgamma, pbeta, pgamma, pnorm/qnorm, pt/qt/dt, dnorm
│   ├── Descriptive.lean       # sum, mean, var, sd, median, quantile, min, max, cov, cor
│   ├── Format.lean            # number formatting (similar to R's format, format.pval)
│   ├── Htest.lean             # htest structure, R-style output, t.test
│   ├── Dist.lean              # d/p/q/r functions for various continuous and discrete distributions (R-style)
│   ├── Scaler.lean            # compat alias to Data.Scaler (in data/)
├── Demo.lean                  # usage examples
└── tests/
    ├── Check.lean             # prints high-precision reference values on the Lean side
    ├── reference.py           # computes reference values with SciPy for comparison
    └── run_check.sh           # runs all of the above checks in one go
```

## Usage

```bash
cd rstat
lake build
lake env lean --run Demo.lean  # demo: descriptive statistics, distribution functions, random numbers, various t.test
```

## API correspondence

### Descriptive statistics

| R | rstat | Description |
|---|---|---|
| `length(x)` | `RStat.length x` | length |
| `sum(x)` | `RStat.sum x` | sum |
| `mean(x)` | `RStat.mean x` | mean |
| `var(x)` | `RStat.var x` | sample variance (dividing by n-1) |
| `sd(x)` | `RStat.sd x` | sample standard deviation |
| `median(x)` | `RStat.median x` | median |
| `quantile(x, p)` | `RStat.quantile x p` | quantile (type 7, same as R's default) |
| `min(x)` / `max(x)` | `RStat.min x` / `RStat.max x` | minimum, maximum |
| `cov(x, y)` | `RStat.cov x y` | covariance |
| `cor(x, y)` | `RStat.cor x y` | Pearson correlation coefficient |

### Distribution functions

Every distribution provides R-style `d*` (density or pmf), `p*` (cumulative distribution), and `q*` (quantile) functions; most distributions also have `r*` random number generation (IO versions). For discrete distributions, the `d*`, `p*`, `q*`, and `r*` functions take the count as a `Nat` (in R it is a real number; a non-negative integer is more precise in Lean).

#### Continuous distributions

| R | rstat | Description |
|---|---|---|
| `dnorm / pnorm / qnorm` | `dnorm x (mean := 0) (sd := 1)` etc. | normal distribution (`rnorm` is provided) |
| `dt / pt / qt` | `dt x df` etc. | t distribution (the df of `rt df` is a `Nat`) |
| `dchisq / pchisq / qchisq` | `dchisq x df` etc. | chi-squared distribution (`rchisq df` is a `Nat`) |
| `df / pf / qf` | `dF x df1 df2` etc. | F distribution (Lean avoids the name `df`, hence `dF`, `pF`, `qF`, `rF`) |
| `dexp / pexp / qexp` | `dexp x (rate := 1)` etc. | exponential distribution (`rexp`) |
| `dunif / punif / qunif` | `dunif x (a := 0) (b := 1)` etc. | uniform distribution (`runif`) |
| `dgamma / pgamma / qgamma` | `dgamma x shape (scale := 1)` etc. | gamma distribution (`rgamma`, Marsaglia-Tsang) |
| `dbeta / pbeta / qbeta` | `dbeta x shape1 shape2` etc. | Beta distribution (`rbeta`) |
| `dweibull / pweibull / qweibull` | `dweibull x shape (scale := 1)` etc. | Weibull distribution (`rweibull`) |
| `dlogis / plogis / qlogis` | `dlogis x (location := 0) (scale := 1)` etc. | logistic distribution (`rlogis`) |
| `dcauchy / pcauchy / qcauchy` | `dcauchy x (location := 0) (scale := 1)` etc. | Cauchy distribution (`rcauchy`) |

#### Discrete distributions

| R | rstat | Description |
|---|---|---|
| `dbinom / pbinom / qbinom` | `dbinom k size prob` etc. | binomial distribution (`rbinom size prob`) |
| `dpois / ppois / qpois` | `dpois k lambda` etc. | Poisson distribution (`rpois lambda`, Knuth's algorithm) |
| `dgeom / pgeom / qgeom` | `dgeom k prob` etc. | geometric distribution: number of failures before the first success (`rgeom`) |
| `dnbinom / pnbinom / qnbinom` | `dnbinom k size prob` etc. | negative binomial distribution: number of failures before the size-th success (`rnbinom`) |

`qbinom`, `qpois`, `qgeom`, and `qnbinom` return `Nat`. The seeds of the random number functions come from `IO.rand`; they are not compatible with R's `set.seed`, and the results differ on every run.

#### Special functions

| R | rstat | Description |
|---|---|---|
| `lgamma(x)` / `gamma(x)` | `lgamma x` / `gamma x` | log-gamma and gamma (x > 0) |
| `pbeta(q, a, b)` | `pbeta q a b` | regularized incomplete beta |
| `pgamma(q, shape, scale)` | `pgamma q shape (scale := 1)` | regularized incomplete gamma |

### Hypothesis testing

`«t.test»` is the Lean name for R's `t.test` (Lean allows identifiers containing dots to be wrapped in `«»`). The parameter names and default values are the same as in R:

| R parameter | rstat parameter | Default |
|---|---|---|
| `x` | `x : Array Float` | required |
| `y` | `y : Option (Array Float)` | `none` (one-sample) |
| `alternative` | `alternative : Alt` | `.twoSided` (also `.less`, `.greater`) |
| `mu` | `mu : Float` | `0` |
| `paired` | `paired : Bool` | `false` |
| `var.equal` | `varEqual : Bool` | `false` |
| `conf.level` | `confLevel : Float` | `0.95` |

The return value is `Except String HTest`: on a parameter error (e.g. too few observations, or paired samples of different lengths) it returns an error message, otherwise it returns an `HTest`. The fields of `HTest` correspond to R's htest object: `statistic`, `parameter` (degrees of freedom), `pValue`, `confInt`, `estimate`, `stdErr`, etc., and `toString` prints a layout close to R's.

## Example usage

```lean
import RStat
open RStat

def before : Array Float := #[5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9]
def after  : Array Float := #[6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1]

-- 雙樣本 Welch t 檢定（R 的 t.test(before, after)）
#eval match «t.test» before (some after) with
  | .ok h => IO.println h
  | .error e => IO.println e

-- 單樣本，虛無假設 mu = 5.5，等同 R 的 t.test(before, mu = 5.5)
-- 成對檢定，等同 R 的 t.test(before, after, paired = TRUE)
-- 單尾檢定，等同 R 的 t.test(before, after, alternative = "less")
```

`showTest` in Demo.lean is a wrapper around the `match` above.

### Example output

The following is the actual output of `«t.test» before (some after)` (Lean 4.36.0):

```
	Welch Two Sample t-test

data:  x and y
t = -4.78, df = 17.88, p-value = 0.0001523
alternative hypothesis: true difference in means is not equal to 0
95 percent confidence interval:
 -1.296 -0.5043
sample estimates:
mean of x mean of y
    5.650     6.550
```

Output of the paired test:

```
	Paired t-test

data:  x and y
t = -4.357, df = 9, p-value = 0.001831
alternative hypothesis: true mean difference is not equal to 0
95 percent confidence interval:
 -1.367 -0.4327
sample estimates:
mean difference
        -0.9000
```

## Validation

To confirm numerical correctness, I compared the results of all functions and `t.test` against SciPy 1.18.1 — 117 items in total, covering:

- Descriptive statistics and the correlation coefficient.
- `pnorm`, `qnorm`, `pt`, `qt`, `dt`, `dnorm`, `pbeta`, `pgamma`, `lgamma`.
- Continuous-distribution `d/p/q`: uniform, exponential, logistic, Cauchy, Weibull, gamma (including scale), beta, chi-squared, F.
- Discrete-distribution `d/p/q`: binomial, Poisson, geometric, negative binomial.
- One-sample (two-sided, one-sided, various `mu`), Welch (two-sided, one-sided, various `mu`), equal-variance, various confidence levels, paired (two-sided, one-sided).

Result: all 117 items agree, with relative error within 1e-7.

The `r*` random number functions were additionally checked via sampling statistics: with 10000 samples, the sample means and standard deviations match the theoretical values of each distribution (e.g. (0, 1) for `rnorm`, (6, 3.464) for `rgamma(3, 2)`, (3, 1.449) for `rbinom(10, 0.3)`, etc.).

To run:

```bash
sh tests/run_check.sh
```

SciPy must be installed first (`pip install scipy`).

## Differences from R

- The numerical methods used here (Lanczos lgamma, continued fractions for the incomplete beta and gamma, bisection for quantiles) differ from the algorithms R uses; the results agree within 1e-7 but are not bit-for-bit identical.
- The output format is close to R's but not exactly the same. For example, R aligns the number of decimal places across a vector, while rstat formats each number individually.
- `NA` (missing values) is not supported yet. If a sample contains `NaN`, the result may be `NaN`.
- There is no formula interface (`y ~ g`); the data must be passed in explicitly.
- `alternative` is the `Alt` enumeration, not a string.

## Not yet implemented

- Other tests: `var.test`, `cor.test`, `chisq.test`, `wilcox.test`, `prop.test`.
- `set.seed` and a reproducible RNG state (currently the `r*` functions use `IO.rand`, so the results differ on every run).
- The hypergeometric distribution (`dhyper` etc.).
- Data frames and the formula interface.

These are directions for future extensions.
