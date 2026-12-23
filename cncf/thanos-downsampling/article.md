# Zoom Out in Thanos and a 96% CPU Spike Shows as 33% or Vanishes

I put one 45-second spike to 96% CPU into Thanos v0.42.5 and zoomed out. A plain `worker_cpu_percent` panel showed 96, then 23.5, then 33.0, then 22.5. The spike never left the data. The query asked the wrong question. `max_over_time(worker_cpu_percent[30m])` showed 96 at every zoom level.

[img-01]

## A card for every 5 minutes

Think of a class register. The teacher writes every test score in a book. That book is raw data: one scrape every 15 seconds.

After a while, the book gets too big. So Thanos copies it onto index cards. One card holds 5 minutes. Each card has five lines: lowest, highest, total, how many, and a counter line for rate().

The compactor writes 5-minute cards from raw blocks that cover at least 40 hours. It writes 1-hour cards from 5-minute blocks that cover at least 10 days.

My spike card, 14:25 to 14:30, holds 20 scrapes. Three of them are 96. Highest: 96. Total: 659.7. How many: 20.

[img-02]

## Your zoom picks the cards

With `--query.auto-downsampling`, Thanos picks the data from your step (the gap between two dots on the graph). Here is the line, from `pkg/api/query/v1.go` at v0.42.5:

```go
// If no max_source_resolution is specified fit at least 5 samples between steps.
maxSourceResolution, apiErr := qapi.parseDownsamplingParamMillis(r, step/5)
```

The store then reads the coarsest data that is not coarser than that. So 5-minute cards start at step 25m, not 5m. 1-hour cards start at step 5h. The demo log agrees: step 24m read raw, step 25m read 5m.

[img-03]

## The wrong way

This panel query is wrong for spikes:

```
worker_cpu_percent
```

A graph is one dot per step. Each dot reads one value. On raw data, that is one scrape. On cards, it is one card.

Real peaks from the demo, one day, same spike:

```
step  data  bare gauge peak
15s   raw   96.000
5m    raw   23.500
25m   5m    22.390
30m   5m    32.985
1h    5m    22.505
5h    1h    22.830
```

Look at 5m. The spike is gone on raw data, before any downsampling. The dots land at 14:25 and 14:30. The spike sits at 14:27.

At 30m, the dot at 14:30 reads the 14:25 card. A bare query reads total / how many: 659.7 / 20 = 32.985. That 33 is luck. At 25m and 1h, no dot reads that card.

Forcing raw does not help. With `max_source_resolution=0s` at step 30m, the peak was 23.5.

## The function picks the line on the card

Thanos reads the PromQL function name and asks for matching lines. From `pkg/query/querier.go`, trimmed:

```go
if f == "max" || strings.HasPrefix(f, "max_") {
    return []storepb.Aggr{storepb.Aggr_MAX}
}
// ...
// In the default case, we retrieve count and sum to compute an average.
return []storepb.Aggr{storepb.Aggr_COUNT, storepb.Aggr_SUM}
```

A bare gauge, `avg_over_time` and `sum` all get the average. `max_over_time` gets the highest line. `rate` and `increase` get the counter line.

[img-04]

## The fix

Ask for the peak. Use a range at least as long as the step:

```
max_over_time(worker_cpu_percent[30m])
```

Demo output:

```
step  data  max_over_time peak
15s   raw   96.000
5m    raw   96.000
25m   5m    96.000
30m   5m    96.000
1h    5m    96.000
5h    1h    96.000
```

Same answer on raw, 5m and 1h data. No flag change needed.

[img-05]

## Limits / when to skip it

- One synthetic series, one 12-day block written straight to a local bucket, then real `thanos compact`, `thanos store` and `thanos query` on localhost. Three runs, identical output.
- Real setups upload 2-hour blocks. You only get cards once the compactor has built blocks of 40 hours (5m) and 10 days (1h).
- I tested the default Prometheus engine, not `--query.promql-engine=thanos`.
- `max_over_time` hides dips. Use `min_over_time` for those.
- Skip it if your panel really wants the average. A bare gauge is fine for slow, smooth signals.

Open your busiest CPU panel and zoom out to a week. Does the query start with `max_over_time`, or with the bare metric?
