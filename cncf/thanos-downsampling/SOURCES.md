# Sources

Versions: Thanos v0.42.5 (release binary and source tag, commit 4f05efe), Prometheus Go module v0.309.1 (the version Thanos v0.42.5 pins).

## Thanos docs (tag v0.42.5)
- Querier, "Auto downsampling" (max_source_resolution = step / 5): https://github.com/thanos-io/thanos/blob/v0.42.5/docs/components/query.md
- Compactor, "Downsampling" (AggrChunk, 40 hours, 10 days): https://github.com/thanos-io/thanos/blob/v0.42.5/docs/components/compact.md
- Release v0.42.5: https://github.com/thanos-io/thanos/releases/tag/v0.42.5

## Thanos source (tag v0.42.5)
- step/5 default for range queries: https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/api/query/v1.go#L825-L826
- max_source_resolution parsing: https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/api/query/v1.go#L366-L386
- --query.auto-downsampling flag: https://github.com/thanos-io/thanos/blob/v0.42.5/cmd/thanos/query.go#L128-L129
- Dynamic lookback delta: https://github.com/thanos-io/thanos/blob/v0.42.5/cmd/thanos/query.go#L701-L730
- Which aggregate each PromQL function reads (aggrsFromFunc): https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/query/querier.go#L256-L275
- range/2 cap for rate and friends: https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/query/querier.go#L512-L519
- Average from sum and count: https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/query/iter.go#L154-L166
- Store picks the coarsest allowed resolution (getFor): https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/store/bucket.go#L2374-L2417
- 5m / 1h levels and the 40h / 10d block length rule: https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/compact/downsample/downsample.go#L42-L49
- Window math (currentWindow) and the five aggregates: https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/compact/downsample/downsample.go#L287-L292 and #L607-L623
- Compactor block length checks: https://github.com/thanos-io/thanos/blob/v0.42.5/pkg/compact/compact.go#L759 and #L775

## Prometheus
- Function name passed to the store (extractFuncFromPath): https://github.com/prometheus/prometheus/blob/v3.9.1/promql/engine.go#L1046-L1061 (Go module v0.309.1)
- Range query API (one evaluation per step): https://prometheus.io/docs/prometheus/latest/querying/api/#range-queries
- max_over_time and other *_over_time functions: https://prometheus.io/docs/prometheus/latest/querying/functions/#aggregation_over_time

## Demo
- example/run.sh, example/gen/main.go, example/query.py, example/run-output.txt (this repo)
