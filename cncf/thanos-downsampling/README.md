# Thanos downsampling: why a zoomed-out panel hides a 96% CPU spike

A runnable demo with real Thanos v0.42.5 binaries. One 45-second CPU spike to 96% goes into a 12-day block. `thanos compact` downsamples it to 5m and 1h. `thanos store` and `thanos query --query.auto-downsampling` serve it. Then we zoom out with real `/api/v1/query_range` calls and watch what the panel would draw.

## Key results (from [example/run-output.txt](example/run-output.txt))

Bare gauge `worker_cpu_percent`, one day around the spike, peak of the returned line:

| step | data read | bare gauge peak | max_over_time(x[step]) peak |
|---|---|---|---|
| 15s | raw | 96.000 | 96.000 |
| 5m | raw | 23.500 | 96.000 |
| 24m | raw | 23.400 | |
| 25m | 5m | 22.390 | 96.000 |
| 30m | 5m | 32.985 | 96.000 |
| 1h | 5m | 22.505 | 96.000 |
| 5h | 1h | 22.830 | 96.000 |

At step 30m:

| query | data read | peak |
|---|---|---|
| `worker_cpu_percent` | 5m | 32.985 |
| `worker_cpu_percent` + `max_source_resolution=0s` | raw | 23.500 |
| `avg_over_time(worker_cpu_percent[30m])` | 5m | 23.838 |
| `max_over_time(worker_cpu_percent[30m])` | 5m | 96.000 |
| `max_over_time(worker_cpu_percent[30m])` + `max_source_resolution=0s` | raw | 96.000 |
| `max(worker_cpu_percent)` | 5m | 96.000 |
| `max(worker_cpu_percent)` + `max_source_resolution=0s` | raw | 23.500 |
| `sum(worker_cpu_percent)` | 5m | 32.985 |
| `rate(worker_jobs_total[5m])` | raw | 16.316 |
| `rate(worker_jobs_total[30m])` | 5m | 11.200 |

"data read" comes from the store's own debug log line `Blocks source resolutions`, not from a guess.

Three takeaways:

1. **A bare gauge is one dot per step.** At step 5m the dots land at 14:25 and 14:30, the spike sits at 14:27, and it is gone on raw data before any downsampling.
2. **Auto-downsampling uses step / 5, not step.** 5m data is read from step 25m, 1h data from step 5h.
3. **The PromQL function picks which aggregate Thanos reads.** A bare gauge reads sum / count (an average). `max_over_time` reads the max aggregate and keeps 96 at every zoom level.

The 32.985 at step 30m is luck: the dot at 14:30 reads the 5m window [14:25:00, 14:30:00), which holds 20 scrapes, 3 of them at 96, sum 659.7, so 659.7 / 20 = 32.985. At step 25m and 1h no dot reads that window.

## Setup

- Linux amd64, bash, curl, tar, python3 (stdlib only), Go 1.24.9+ (to build the data generator; the first build downloads the Prometheus tsdb module).
- Free localhost ports 19902, 19911-19914.

## Run

```
cd example
./run.sh
```

`run.sh` downloads `thanos-0.42.5.linux-amd64.tar.gz` from GitHub Releases into `example/bin/`, checks it against the release `sha256sums.txt`, builds the generator, and runs everything in `/tmp/thanos-downsampling-demo` (override with `WORK=...`). About 9 seconds per run after the first download. Three runs gave byte-identical output.

## What the demo does

1. `gen/main.go` writes one raw Prometheus TSDB block with the Prometheus tsdb `BlockWriter` (module v0.309.1, the one Thanos v0.42.5 pins):
   - `worker_cpu_percent{job="checkout-worker"}`, every 15s, 2026-12-01 00:00 -> 2026-12-13 00:00 UTC (69,120 scrapes).
   - Baseline 20.5 to 23.5 (seeded random, so every run is the same).
   - Spike: 96 at 14:27:00, 14:27:15 and 14:27:30 UTC on 2026-12-06 (3 scrapes, about 45 seconds).
   - `worker_jobs_total` counter: 10 jobs/s, 50 jobs/s during the spike.
   - It adds a Thanos section to `meta.json` (`cluster="demo"`, resolution 0), like a sidecar upload.
2. `thanos compact --consistency-delay=0s` on a FILESYSTEM bucket. One run does both passes: raw -> 5m (6,912 samples) and 5m -> 1h (580 samples).
3. `thanos store --log.level=debug` and `thanos query --query.auto-downsampling` on localhost.
4. `query.py` calls `/api/v1/query_range` for 2026-12-06 00:00 -> 2026-12-07 00:00 UTC and prints the peak, the point count, and the resolution the store read.

### Full config

```
thanos compact --data-dir=$WORK/compact --objstore.config-file=$WORK/bucket.yml \
  --consistency-delay=0s --http-address=127.0.0.1:19902
thanos store --data-dir=$WORK/store --objstore.config-file=$WORK/bucket.yml \
  --grpc-address=127.0.0.1:19911 --http-address=127.0.0.1:19912 --log.level=debug
thanos query --query.auto-downsampling \
  --endpoint.sd-config="endpoints: [{address: '127.0.0.1:19911'}]" \
  --grpc-address=127.0.0.1:19914 --http-address=127.0.0.1:19913
```

`bucket.yml`:

```
type: FILESYSTEM
config:
  directory: /tmp/thanos-downsampling-demo/bucket
```

## How Thanos decides (v0.42.5 source)

**1. step / 5.** `pkg/api/query/v1.go` lines 825-826:

```go
// If no max_source_resolution is specified fit at least 5 samples between steps.
maxSourceResolution, apiErr := qapi.parseDownsamplingParamMillis(r, step/5)
```

This default only applies with `--query.auto-downsampling` (default false) or `max_source_resolution=auto`. An explicit `max_source_resolution` wins (lines 366-386).

**2. Coarsest allowed block.** `pkg/store/bucket.go` `getFor` (line 2384) skips resolutions while `s.resolutions[i] > maxResolutionMillis`, so it takes the coarsest one that is not above the limit, and fills gaps with finer blocks.

**3. Function name -> aggregate.** `pkg/query/querier.go` `aggrsFromFunc` (lines 256-275):

```go
if f == "min" || strings.HasPrefix(f, "min_") { return []storepb.Aggr{storepb.Aggr_MIN} }
if f == "max" || strings.HasPrefix(f, "max_") { return []storepb.Aggr{storepb.Aggr_MAX} }
if f == "count" || strings.HasPrefix(f, "count_") { return []storepb.Aggr{storepb.Aggr_COUNT} }
// f == "sum" falls through here since we want the actual samples.
if strings.HasPrefix(f, "sum_") { return []storepb.Aggr{storepb.Aggr_SUM} }
if f == "increase" || f == "rate" || f == "irate" || f == "resets" || f == "xincrease" || f == "xrate" {
    return []storepb.Aggr{storepb.Aggr_COUNTER}
}
// In the default case, we retrieve count and sum to compute an average.
return []storepb.Aggr{storepb.Aggr_COUNT, storepb.Aggr_SUM}
```

(Condensed onto single lines here.) The name comes from Prometheus `extractFuncFromPath` (promql/engine.go, Prometheus v3.9.1 / Go module v0.309.1): the innermost aggregation operator or function call around the selector, or "" for a bare selector or a binary expression.

**4. Downsampling.** `pkg/compact/downsample/downsample.go`: 5m and 1h levels (lines 42-43); a raw block must be at least 40h long and a 5m block at least 10 days long (lines 48-49, checked in `pkg/compact/compact.go` lines 759 and 775). Each window stores sum, min, max, count and counter (lines 607-623). A window [14:25:00, 14:30:00) is stamped 14:29:59.999 (`currentWindow`, line 287).

## Gotchas

- **Forcing raw does not fix a bare gauge.** `max_source_resolution=0s` gave 23.5 at step 30m. The problem is one dot per step, not the data.
- **`max()` flips.** `max(worker_cpu_percent)` passes the name "max" to Thanos, so on 5m data it reads the max aggregate (96). On raw data it is a max across series at each dot, so it shows 23.5. Same query, opposite answers, depending on the step.
- **`sum()` reads averages.** `sum(x)` on 5m data sums each series' window average (32.985 here), not the raw samples.
- **Short rate windows force raw.** For rate, irate, increase, delta, idelta, deriv, predict_linear, holt_winters and double_exponential_smoothing the querier caps the resolution at range / 2 (`pkg/query/querier.go` lines 33-43 and 512-519). `rate(x[5m])` at step 30m read raw.
- **Lookback grows.** With max_source_resolution above 5m, the lookback becomes 1h (hidden flag `--query.dynamic-lookback-delta`, default true; `LookbackDeltaFactory` in `cmd/thanos/query.go`). That is why each 30m dot still finds a 5m window.
- **Docs vs code on "40 hours".** `docs/components/compact.md` says raw data "older than 40 hours" is downsampled. The code checks block length (MaxTime - MinTime >= 40h). In normal setups the compactor only builds blocks that long from data that old, so they usually agree. This demo writes one 288h block directly, so it does not test the difference.
- **Use a range at least as long as the step.** `max_over_time(x[1m])` at a 30m step would still skip most of the time between dots.
- **`max_over_time` hides dips.** Use `min_over_time` when the low point matters.

## Limits

- One synthetic series and one directly written 12-day block. Real Prometheus uploads 2-hour blocks, and the compactor merges them first.
- Default PromQL engine (`prometheus`). The Thanos engine (`--query.promql-engine=thanos`) and the query frontend were not tested.
- No Grafana. The demo calls the HTTP API with fixed steps; your panel's step depends on its time range, width and settings.
- Float samples only. Native histograms keep only counter, count and sum when downsampled (per the compactor docs).

## Files

- `example/run.sh`: the whole demo.
- `example/gen/main.go`, `go.mod`, `go.sum`: block generator.
- `example/query.py`: queries and summary.
- `example/run-output.txt`: exact output of the run quoted above.
- `article.md`, `article-images/`: the short write-up and its pictures.
- `SOURCES.md`: docs and source links, pinned to v0.42.5.
