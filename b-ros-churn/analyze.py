#!/usr/bin/env python3
"""Usage: analyze.py WARMUP_S results/a.csv [results/b.csv ...]
Least-squares slope of (RssAnon + VmSwap) vs time after WARMUP_S, in MiB/h, per process.
Writes results/summary.md and results/plot.png."""
import csv, sys, os
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

warm = float(sys.argv[1]); files = sys.argv[2:]
rows = []
fig, axes = plt.subplots(1, 2, figsize=(11, 4))
for f in files:
    name = os.path.basename(f)[:-4]
    d = {}
    for r in csv.DictReader(open(f)):
        d.setdefault(r["proc"], []).append((float(r["t_s"]), float(r["total_kb"]) / 1024))
    cyc = ""
    try:
        cyc = open(f[:-4] + ".cycles").read().split()[-1]
    except OSError:
        pass
    out = {"name": name, "cycles": cyc}
    for ax, p in zip(axes, ("router", "churn")):
        t, m = (np.array(x) for x in zip(*d[p]))
        ax.plot(t / 60, m, label=name)
        sel = t >= warm
        slope, icpt = np.polyfit(t[sel], m[sel], 1)
        # standard error of the slope
        res = m[sel] - (slope * t[sel] + icpt)
        se = np.sqrt(res.var(ddof=2) / ((t[sel] - t[sel].mean()) ** 2).sum())
        out[p] = (slope * 3600, se * 3600, m[sel][0], m[-1])
    rows.append(out)
for ax, p in zip(axes, ("rmw_zenohd", "churn process")):
    ax.set_title(f"{p}: RssAnon + VmSwap")
    ax.set_xlabel("minutes"); ax.set_ylabel("MiB"); ax.axvline(warm / 60, ls=":", c="gray"); ax.legend()
plt.tight_layout(); plt.savefig(os.path.join(os.path.dirname(files[0]), "plot.png"), dpi=110)
with open(os.path.join(os.path.dirname(files[0]), "summary.md"), "w") as o:
    o.write("| run | cycles | rmw_zenohd MiB/h (+-1 s.e.) | zenohd MiB at warm-up end / end | churn MiB/h (+-1 s.e.) | churn MiB at warm-up end / end |\n|---|---|---|---|---|---|\n")
    for r in rows:
        a, b = r["router"], r["churn"]
        o.write(f"| {r['name']} | {r['cycles']} | {a[0]:.2f} (+-{a[1]:.2f}) | {a[2]:.1f} / {a[3]:.1f} | {b[0]:.2f} (+-{b[1]:.2f}) | {b[2]:.1f} / {b[3]:.1f} |\n")
print(open(os.path.join(os.path.dirname(files[0]), "summary.md")).read())
