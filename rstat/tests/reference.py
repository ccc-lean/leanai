"""以 SciPy 計算參考值，並與 Lean 端 tests/Check.lean 的輸出逐項比對。"""
import os
import math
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
# 連續分佈：d / p / q
put("dunif_0.3_2_5", stats.uniform.pdf(0.3, 2, 3)); put("punif_3.5_2_5", stats.uniform.cdf(3.5, 2, 3))
put("qunif_0.4_2_5", stats.uniform.ppf(0.4, 2, 3))
put("dexp_0.5_2", stats.expon.pdf(0.5, scale=0.5)); put("pexp_0.8_2", stats.expon.cdf(0.8, scale=0.5))
put("qexp_0.9_0.5", stats.expon.ppf(0.9, scale=2))
put("dlogis_1.2", stats.logistic.pdf(1.2)); put("dlogis_2_3_0.5", stats.logistic.pdf(2, loc=3, scale=0.5))
put("plogis_0.7", stats.logistic.cdf(0.7)); put("qlogis_0.8", stats.logistic.ppf(0.8))
put("dcauchy_0.5", stats.cauchy.pdf(0.5)); put("pcauchy_1.5_2_0.5", stats.cauchy.cdf(1.5, loc=2, scale=0.5))
put("qcauchy_0.75", stats.cauchy.ppf(0.75))
put("dweibull_1.5_2", stats.weibull_min.pdf(1.5, 2)); put("dweibull_2_3_2", stats.weibull_min.pdf(2, 3, scale=2))
put("pweibull_1.2_1.5", stats.weibull_min.cdf(1.2, 1.5)); put("qweibull_0.6_2_3", stats.weibull_min.ppf(0.6, 2, scale=3))
put("dgamma_2.5_3_2", stats.gamma.pdf(2.5, 3, scale=2)); put("pgamma_5_3_2", stats.gamma.cdf(5, 3, scale=2))
put("qgamma_0.7_3_2", stats.gamma.ppf(0.7, 3, scale=2))
put("dbeta_0.4_2_3", stats.beta.pdf(0.4, 2, 3)); put("qbeta_0.3_2_5", stats.beta.ppf(0.3, 2, 5))
put("dchisq_2.5_4", stats.chi2.pdf(2.5, 4)); put("pchisq_3.5_6", stats.chi2.cdf(3.5, 6))
put("qchisq_0.95_5", stats.chi2.ppf(0.95, 5))
put("dF_1.2_5_8", stats.f.pdf(1.2, 5, 8)); put("pF_1.5_4_7", stats.f.cdf(1.5, 4, 7))
put("qF_0.9_3_10", stats.f.ppf(0.9, 3, 10))
# 離散分佈：d / p / q（R 的 geom 是失敗次數，scipy 的 geom 是到成功為止的試驗次數，差 1）
put("dbinom_3_10_0.3", stats.binom.pmf(3, 10, 0.3)); put("pbinom_4_10_0.3", stats.binom.cdf(4, 10, 0.3))
put("qbinom_0.7_10_0.3", stats.binom.ppf(0.7, 10, 0.3))
put("dpois_2_3.5", stats.poisson.pmf(2, 3.5)); put("ppois_3_2.5", stats.poisson.cdf(3, 2.5))
put("qpois_0.8_4.2", stats.poisson.ppf(0.8, 4.2))
put("dgeom_3_0.25", stats.geom.pmf(4, 0.25)); put("pgeom_2_0.4", stats.geom.cdf(3, 0.4))
put("qgeom_0.9_0.3", stats.geom.ppf(0.9, 0.3) - 1)
put("dnbinom_4_5_0.3", stats.nbinom.pmf(4, 5, 0.3)); put("pnbinom_6_5_0.3", stats.nbinom.cdf(6, 5, 0.3))
put("qnbinom_0.5_5_0.3", stats.nbinom.ppf(0.5, 5, 0.3))
# 敘述統計補完
xr = np.array([1.0, 2.0, 2.0, 4.0, 5.0, 5.0, 5.0, 8.0])
put("skewness_x", stats.skew(xr, bias=True))
put("kurtosis_x", stats.kurtosis(xr, fisher=True, bias=True))
put("iqr_x", stats.iqr(xr))
put("mad_x", 1.4826 * stats.median_abs_deviation(xr))  # R 的 mad 常數
Xm = np.column_stack([before, after])
put("covmat_00", np.cov(Xm, rowvar=False)[0, 0])
put("covmat_01", np.cov(Xm, rowvar=False)[0, 1])
put("covmat_11", np.cov(Xm, rowvar=False)[1, 1])
put("cormat_01", np.corrcoef(Xm, rowvar=False)[0, 1])
# 敘述統計補完：rank 與 table
for i, rv in enumerate(stats.rankdata(xr, method="average")):
    put(f"rank_{i}", rv)
for v, c in zip(*np.unique(xr, return_counts=True)):
    put(f"tbl_c_{int(v)}", c)
# 假設檢定
bt = stats.binomtest(65, 100, 0.5)
put("binom stat", 65)
put("binom df", 100)
put("binom p", bt.pvalue)
ci_cp = bt.proportion_ci(method="exact")
put("binom lo", ci_cp.low)
put("binom hi", ci_cp.high)
O = [80.0, 20.0]; E = [50.0, 50.0]
stat_prop = sum((o - e) ** 2 / e for o, e in zip(O, E))
put("prop stat", stat_prop)
put("prop df", 1)
put("prop p", 1 - stats.chi2.cdf(stat_prop, 1))
phat, zq, nn = 0.8, stats.norm.ppf(0.975), 100
denom = 1 + zq ** 2 / nn
center = phat + zq ** 2 / (2 * nn)
half = zq * math.sqrt(phat * (1 - phat) / nn + zq ** 2 / (4 * nn ** 2))
put("prop lo", (center - half) / denom)
put("prop hi", (center + half) / denom)
put("chisqgof stat", stats.chisquare([10, 20, 30]).statistic)
put("chisqgof df", 2)
put("chisqgof p", stats.chisquare([10, 20, 30]).pvalue)
put("chisqgof lo", 0)
put("chisqgof hi", 0)
cind = stats.chi2_contingency([[10, 20], [20, 30]], correction=False)
put("chisqind stat", cind.statistic)
put("chisqind df", 1)
put("chisqind p", cind.pvalue)
put("chisqind lo", 0)
put("chisqind hi", 0)
F_v = np.var(before, ddof=1) / np.var(after, ddof=1)
put("vartest stat", F_v)
put("vartest df", 9)
put("vartest p", 2 * min(stats.f.cdf(F_v, 9, 9), 1 - stats.f.cdf(F_v, 9, 9)))
put("vartest lo", F_v / stats.f.ppf(0.975, 9, 9))
put("vartest hi", F_v / stats.f.ppf(0.025, 9, 9))
xp5 = np.array([1.0, 2.0, 3.0, 4.0, 5.0])
yp5 = np.array([2.0, 1.0, 4.0, 3.0, 5.0])
pr = stats.pearsonr(xp5, yp5)
put("cortest stat", pr.statistic * math.sqrt(3 / (1 - pr.statistic ** 2)))  # t 統計量
put("cortest df", 3)
put("cortest p", pr.pvalue)
z_f = math.atanh(pr.statistic)
se_f = 1 / math.sqrt(5 - 3)
put("cortest lo", math.tanh(z_f - stats.norm.ppf(0.975) * se_f))
put("cortest hi", math.tanh(z_f + stats.norm.ppf(0.975) * se_f))
put("spearman_p", stats.spearmanr(xp5, yp5).pvalue)
put("wilcox_p", stats.mannwhitneyu([1., 2., 3., 4., 5.], [2., 3., 4., 5., 6.], method="asymptotic").pvalue)
put("wilcoxp_p", stats.wilcoxon([1., 2., 3., 4., 5.], [2., 1., 4., 3., 5.], correction=True, mode="asymptotic").pvalue)
ksr = stats.kstest([1., 2., 3., 4., 5.], "norm", method="asymp")
put("ks_stat", ksr.statistic)
put("ks_p", ksr.pvalue)
put("anova_f", stats.f_oneway([1., 2., 3.], [2., 3., 4.], [5., 6., 7.]).statistic)
put("anova_p", stats.f_oneway([1., 2., 3.], [2., 3., 4.], [5., 6., 7.]).pvalue)
# 第五階段：超幾何、多項、PCA、馬氏距離
from scipy.stats import hypergeom, multinomial
from scipy import spatial
put("dhyper_2_8_4_5", hypergeom.pmf(2, 12, 8, 5))
put("phyper_2_8_4_5", hypergeom.cdf(2, 12, 8, 5))
put("qhyper_09_8_4_5", hypergeom.ppf(0.9, 12, 8, 5))
put("dmultinom_211", multinomial.pmf([2, 1, 1], 4, [0.5, 0.3, 0.2]))
Xp = np.array([[1.0, 1.0], [2.0, 2.0], [3.0, 3.0], [4.0, 4.0], [1.2, 1.4],
               [2.8, 2.6], [3.5, 3.9], [4.2, 4.1]])
covp = np.cov(Xp, rowvar=False)
vals_p, vecs_p = np.linalg.eigh(covp)
put("pca_sdev0", np.sqrt(vals_p[::-1])[0])
put("pca_sdev1", np.sqrt(vals_p[::-1])[1])
put("pca_abs0", np.abs(vecs_p[0, 1]))
put("pca_abs1", np.abs(vecs_p[1, 1]))
put("pca_prop0", vals_p[::-1][0] / vals_p.sum())
cov2 = np.array([[1.0, 0.5], [0.5, 1.0]])
put("mahal_2_2", spatial.distance.mahalanobis([2.0, 2.0], [0.0, 0.0], np.linalg.inv(cov2)))
# 線性模型 lm（R 的 F 檢定分子自由度不含截距）
Xl = np.array([[0.0], [1.0], [2.0], [3.0], [4.0]])
yl = np.array([1.1, 2.9, 5.3, 6.7, 9.1])
Zl = np.column_stack([np.ones(5), Xl[:, 0]])
beta_l, *_ = np.linalg.lstsq(Zl, yl, rcond=None)
resid_l = yl - Zl @ beta_l
rss_l = (resid_l ** 2).sum()
nl, pl = Zl.shape
sigma2_l = rss_l / (nl - pl)
cov_l = sigma2_l * np.linalg.inv(Zl.T @ Zl)
se_l = np.sqrt(np.diag(cov_l))
t_l = beta_l / se_l
p_l = 2 * stats.t.sf(np.abs(t_l), nl - pl)
tss_l = ((yl - yl.mean()) ** 2).sum()
r2_l = 1 - rss_l / tss_l
put("lm_intercept", beta_l[0])
put("lm_coef1", beta_l[1])
put("lm_se0", se_l[0])
put("lm_se1", se_l[1])
put("lm_t0", t_l[0])
put("lm_t1", t_l[1])
put("lm_p0", p_l[0])
put("lm_p1", p_l[1])
put("lm_r2", r2_l)
put("lm_adjr2", 1 - (1 - r2_l) * (nl - 1) / (nl - pl))
put("lm_f", (tss_l - rss_l) / (pl - 1) / sigma2_l)
put("lm_fp", 1 - stats.f.cdf((tss_l - rss_l) / (pl - 1) / sigma2_l, pl - 1, nl - pl))
put("lm_sigma", np.sqrt(sigma2_l))
x0_l = np.array([1.0, 2.5])
fit_l = x0_l @ beta_l
quad_l = x0_l @ np.linalg.inv(Zl.T @ Zl) @ x0_l
tq_l = stats.t.ppf(0.975, nl - pl)
conf_l = tq_l * np.sqrt(sigma2_l * quad_l)
pred_l = tq_l * np.sqrt(sigma2_l * (1 + quad_l))
put("lm_pred_fit", fit_l)
put("lm_pred_conf_lo", fit_l - conf_l)
put("lm_pred_conf_hi", fit_l + conf_l)
put("lm_pred_pred_lo", fit_l - pred_l)
put("lm_pred_pred_hi", fit_l + pred_l)
Xl2 = np.array([[1.0, 1.0], [2.0, 1.0], [3.0, 2.0], [4.0, 2.0]])
yl2 = np.array([6.0, 8.0, 13.0, 15.0])
Zl2 = np.column_stack([np.ones(4), Xl2])
beta2, *_ = np.linalg.lstsq(Zl2, yl2, rcond=None)
put("lm2_intercept", beta2[0])
put("lm2_coef1", beta2[1])
put("lm2_coef2", beta2[2])
r2_2 = 1 - ((yl2 - Zl2 @ beta2) ** 2).sum() / ((yl2 - yl2.mean()) ** 2).sum()
put("lm2_r2", r2_2)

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
