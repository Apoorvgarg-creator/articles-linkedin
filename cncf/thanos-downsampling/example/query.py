"""Runs query_range calls against Thanos Query and prints what a dashboard would show.

For each query it prints: the highest value on the line (the "peak" a reader sees),
how many points came back, and the block resolution Thanos Store actually read
(parsed from the store's debug log line "Blocks source resolutions").
"""
import json
import re
import sys
import time
import urllib.parse
import urllib.request

BASE, STORE_LOG = sys.argv[1], sys.argv[2]
START = 1796515200  # 2026-12-06T00:00:00Z
END = START + 86400  # 2026-12-07T00:00:00Z
RES = {"0": "raw", "300000": "5m", "3600000": "1h"}


def log_size():
    with open(STORE_LOG, "rb") as f:
        return len(f.read())


def resolutions_since(offset):
    with open(STORE_LOG, "rb") as f:
        f.seek(offset)
        text = f.read().decode("utf-8", "replace")
    found = set(re.findall(r"Resolution: (\d+)", text))
    return "+".join(RES.get(r, r) for r in sorted(found, key=int)) or "none"


def run(label, expr, step, extra=None):
    params = {"query": expr, "start": START, "end": END, "step": step}
    params.update(extra or {})
    off = log_size()
    url = BASE + "/api/v1/query_range?" + urllib.parse.urlencode(params)
    body = json.load(urllib.request.urlopen(url))
    time.sleep(0.2)  # let the store flush its debug log line
    assert body["status"] == "success", body
    vals = [float(v) for s in body["data"]["result"] for _, v in s["values"]]
    peak = max(vals) if vals else float("nan")
    opt = " ".join("%s=%s" % kv for kv in (extra or {}).items())
    print("%-34s step=%-4s %-24s points=%-5d peak=%-8.3f read=%s" % (
        label, step, opt, len(vals), peak, resolutions_since(off)))


G = "worker_cpu_percent"
print("-- A. bare gauge, auto-downsampling picks the resolution (max_source_resolution = step/5)")
for step in ["15s", "5m", "20m", "24m", "25m", "30m", "1h", "4h", "5h"]:
    run(G, G, step)

print("-- B. zoomed out, step=30m (the store may read 5m data)")
run(G, G, "30m")
run(G + " forced raw", G, "30m", {"max_source_resolution": "0s"})
run("avg_over_time(...[30m])", "avg_over_time(%s[30m])" % G, "30m")
run("max_over_time(...[30m])", "max_over_time(%s[30m])" % G, "30m")
run("max_over_time(...[30m]) forced raw", "max_over_time(%s[30m])" % G, "30m", {"max_source_resolution": "0s"})
run("max(...)", "max(%s)" % G, "30m")
run("max(...) forced raw", "max(%s)" % G, "30m", {"max_source_resolution": "0s"})
run("sum(...)", "sum(%s)" % G, "30m")
run("rate(worker_jobs_total[5m])", "rate(worker_jobs_total[5m])", "30m")
run("rate(worker_jobs_total[30m])", "rate(worker_jobs_total[30m])", "30m")

print("-- C. zoomed way out, step=5h (the store may read 1h data)")
run(G, G, "5h")
run(G + " forced raw", G, "5h", {"max_source_resolution": "0s"})
run("max_over_time(...[5h])", "max_over_time(%s[5h])" % G, "5h")

print("-- D. the fix: max_over_time(...[step]) at every zoom level")
for step in ["15s", "5m", "25m", "30m", "1h", "5h"]:
    run("max_over_time(...[%s])" % step, "max_over_time(%s[%s])" % (G, step), step)

print("-- E. why 32.985 at step=30m: the one point drawn at 14:30 UTC")
def at(label, expr, ts, extra=None):
    params = {"query": expr, "time": ts}
    params.update(extra or {})
    off = log_size()
    body = json.load(urllib.request.urlopen(BASE + "/api/v1/query?" + urllib.parse.urlencode(params)))
    time.sleep(0.2)
    r = body["data"]["result"]
    v = ("%.3f" % float(r[0]["value"][1])).rstrip("0").rstrip(".") if r else "none"
    opt = " ".join("%s=%s" % kv for kv in (extra or {}).items())
    print("%-46s %-26s value=%-8s read=%s" % (label, opt, v, resolutions_since(off)))

T1430 = START + 14 * 3600 + 30 * 60
B = T1430 - 0.001  # the 5m bucket [14:25:00, 14:30:00) as a raw window
at("raw scrapes 14:25:00-14:29:45 (one 5m bucket)", "count_over_time(%s[5m])" % G, B, {"max_source_resolution": "0s"})
at("  of which at 96", "count_over_time((%s > 90)[5m:15s])" % G, B, {"max_source_resolution": "0s"})
at("  sum of their values", "sum_over_time(%s[5m])" % G, B, {"max_source_resolution": "0s"})
at("  avg (sum / count)", "avg_over_time(%s[5m])" % G, B, {"max_source_resolution": "0s"})
at("5m data, bare gauge at 14:30", G, T1430, {"max_source_resolution": "5m"})
at("5m data, max_over_time[5m] at 14:30", "max_over_time(%s[5m])" % G, T1430, {"max_source_resolution": "5m"})
at("raw data, bare gauge at 14:30", G, T1430, {"max_source_resolution": "0s"})
