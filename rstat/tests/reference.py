"""以 SciPy 計算參考值，並與 Lean 端 tests/Check.lean 的輸出逐項比對。"""
import os
import sys
import numpy as np
from scipy import stats
from scipy.special import gammaln

HERE = os.path.dirname(os.path.abspath(__file__))
before = np.array([5.1, 4.9, 6.2, 5.8, 6.0, 5.5, 5.3, 6.1, 5.7, 5.9])
after = np.array([6.5, 6.8, 5.9, 7.1, 6.4, 6.9, 6.2, 7.0, 6.6, 6.1])
ref = {}

def put(k, v):
    ref[k] = float(v)

def ci(r, conf):
    c = r.confidence_interval(conf)
    return c.low, c.high

def tt(prefix, r, conf=0.95):
    put(prefix + " stat", r.statistic)
    put(prefix + " df", r.df)
    put(prefix + " p", r.pvalue)
    lo, hi = ci(r, conf)
    put(prefix + " lo", lo)
    put(prefix + " hi", hi)

put("mean_before", before.mean()); put("sd_before", before.std(ddof=1))
put("median_before", np.median(before)); put("q25_before", np.percentile(before, 25))
put("cor", np.corrcoef(before, after)[0, 1])
put("pnorm_1.96", stats.norm.cdf(1.96)); put("pnorm_-2.5", stats.norm.cdf(-2.5))
put("qnorm_0.975", stats.norm.ppf(0.975)); put("qnorm_0.001", stats.norm.ppf(0.001))
put("pt_1.5_7", stats.t.cdf(1.5, 7)); put("pt_-3_4", stats.t.cdf(-3, 4)); put("pt_30_3", stats.t.cdf(30, 3))
put("qt_0.975_9", stats.t.ppf(0.975, 9)); put("qt_0.995_2", stats.t.ppf(0.995, 2))
put("qt_0.025_30", stats.t.ppf(0.025, 30))
put("dt_0.5_5", stats.t.pdf(0.5, 5)); put("dnorm_0.7", stats.norm.pdf(0.7))
put("pbeta_0.3_2_5", stats.beta.cdf(0.3, 2, 5))
put("pgamma_3_2", stats.gamma.cdf(3, 2)); put("pgamma_0.5_10", stats.gamma.cdf(0.5, 10))
put("lgamma_0.3", gammaln(0.3)); put("lgamma_7.5", gammaln(7.5))

tt("t1", stats.ttest_1samp(before, 0))
tt("t1mu", stats.ttest_1samp(before, 5.5))
tt("t1less", stats.ttest_1samp(before, 0, alternative="less"))
tt("t1greater", stats.ttest_1samp(before, 5.2, alternative="greater"))
tt("welch", stats.ttest_ind(before, after, equal_var=False))
tt("welch_less", stats.ttest_ind(before, after, equal_var=False, alternative="less"))
# mu = 0.5：把 x 平移 -0.5 後，區間需再加回 0.5 才等於 mean(x) - mean(y) 的區間
r = stats.ttest_ind(before - 0.5, after, equal_var=False, alternative="greater")
put("welch_greater stat", r.statistic); put("welch_greater df", r.df); put("welch_greater p", r.pvalue)
lo, hi = ci(r, 0.95)
put("welch_greater lo", lo + 0.5); put("welch_greater hi", hi + 0.5)
tt("eqvar", stats.ttest_ind(before, after, equal_var=True))
r = stats.ttest_ind(before, after, equal_var=True)
put("eqvar_conf90 stat", r.statistic); put("eqvar_conf90 df", r.df); put("eqvar_conf90 p", r.pvalue)
lo, hi = ci(r, 0.9)
put("eqvar_conf90 lo", lo); put("eqvar_conf90 hi", hi)
tt("paired", stats.ttest_rel(before, after))
tt("paired_greater", stats.ttest_rel(before, after, alternative="greater"))

def load_lean(path):
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.split()
            if len(parts) >= 2:
                out[" ".join(parts[:-1])] = parts[-1]
    return out

def main():
    lean_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "lean_out.txt")
    lean = load_lean(lean_path)
    bad = 0
    for k, v in ref.items():
        if k not in lean:
            print("MISSING", k); bad += 1; continue
        lv = lean[k]
        if lv in ("Inf", "-Inf"):
            ok = (lv == "Inf") == (v == np.inf) and (lv == "-Inf") == (v == -np.inf)
        else:
            lval = float(lv)
            ok = abs(lval - v) <= 1e-7 * max(1.0, abs(v)) or abs(lval - v) < 1e-10
        if not ok:
            bad += 1; print("DIFF", k, "lean =", lv, "ref =", v)
    print(f"比對 {len(ref)} 項，不一致 {bad} 項")
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main())
