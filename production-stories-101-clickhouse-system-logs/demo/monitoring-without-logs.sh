#!/usr/bin/env bash
# Who breaks when ALL system log tables are off? Prometheus endpoint vs Grafana "Query Analysis" vs the built-in dashboard.
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
fresh_dir; cp "$D/demo/local.d/60-no-logs-prometheus.xml" "$D/demo/local.d/61-prometheus.xml" "$BASE/conf/config.d/"
start_server || exit 1
for i in $(seq 1 20); do sql "SELECT $i" >/dev/null; done
echo "=== 1. log tables that exist now:"; sql "SELECT name FROM system.tables WHERE database='system' AND name LIKE '%\\_log' FORMAT TSV"
echo "=== 2. Prometheus endpoint (:19363/metrics) with every log table off:"
curl -s -m 10 http://127.0.0.1:19363/metrics > "$BASE/metrics.txt"; echo "lines: $(wc -l < "$BASE/metrics.txt")"
grep -E "^ClickHouse(ProfileEvents_Query|Metrics_Query|AsyncMetrics_Uptime) " "$BASE/metrics.txt" | head -3
echo "=== 3. Grafana 'Query Analysis' first panel (SELECT count() FROM system.query_log ...):"
sql "SELECT count() AS \"Total queries\" FROM system.query_log WHERE type IN ('QueryFinish')" 2>&1 | head -2 | cut -c1-170
echo "=== 4. built-in /dashboard style query (reads metric_log):"
sql "SELECT count() FROM merge('system', '^metric_log')" 2>&1 | head -2 | cut -c1-170
echo "=== 5. Grafana 'Data Analysis' style query (system.parts) still works:"
sql "SELECT count() >= 0 FROM system.parts FORMAT TSV"
stop_server
