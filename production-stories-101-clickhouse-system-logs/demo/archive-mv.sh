#!/usr/bin/env bash
# Archive option: a materialized view copies every system.query_log row into a long-lived table.
# Questions answered: (1) does a MV on a system table fire? (2) does the archive survive TRUNCATE of the
# log? (3) does the archive keep filling after the log table is rotated to query_log_0 (a config/TTL change)?
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
cnt() { sql "SELECT 'system.query_log', count() FROM system.query_log WHERE query LIKE '%marker_$1%' AND type='QueryFinish' UNION ALL SELECT 'archive.query_log', count() FROM archive.query_log WHERE query LIKE '%marker_$1%' AND type='QueryFinish' FORMAT TSV"; }
burst() { for i in $(seq 1 20); do sql "SELECT $i /* marker_$1 */" >/dev/null; done; sql "SYSTEM FLUSH LOGS"; }
fresh_dir; start_server
sql "SELECT 1" >/dev/null; sql "SYSTEM FLUSH LOGS"        # the log table is created lazily; the MV needs it to exist
echo "=== 1. create archive table + materialized view"
sql "CREATE DATABASE archive;
CREATE TABLE archive.query_log (event_time DateTime, user String, query_id String, type String, query String,
   exception_code Int32, exception String, query_duration_ms UInt64, read_rows UInt64, memory_usage UInt64)
 ENGINE = MergeTree PARTITION BY toYYYYMM(event_time) ORDER BY event_time;
CREATE MATERIALIZED VIEW archive.query_log_mv TO archive.query_log AS
 SELECT event_time, user, query_id, toString(type) AS type, query, exception_code, exception, query_duration_ms, read_rows, memory_usage
 FROM system.query_log;"
echo "=== 2. 20 queries tagged marker_A (expect 20 in both)"; burst A; cnt A
echo "=== 3. TRUNCATE system.query_log; the archive should keep marker_A"; sql "TRUNCATE TABLE system.query_log"; cnt A
echo "=== 4. who depends on which table now?"
sql "SELECT name, dependencies_table FROM system.tables WHERE database='system' AND name LIKE 'query_log%' ORDER BY name FORMAT TSV"
echo "=== 5. add a TTL in config (changes the table definition), restart"
stop_server; add_conf "$D/config.d/10-ttl-system-logs.xml"; start_server
sql "SELECT 1" >/dev/null; sql "SYSTEM FLUSH LOGS"
sql "SELECT name, dependencies_table FROM system.tables WHERE database='system' AND name LIKE 'query_log%' ORDER BY name FORMAT TSV"
echo "=== 6. 20 more queries tagged marker_B (expect 20 in system.query_log; how many in the archive?)"
burst B; cnt B
echo "=== 7. where do marker_B rows live?"
sql "SELECT 'query_log_0 (old copy)', count() FROM system.query_log_0 WHERE query LIKE '%marker_B%' AND type='QueryFinish' UNION ALL SELECT 'query_log (new)', count() FROM system.query_log WHERE query LIKE '%marker_B%' AND type='QueryFinish' FORMAT TSV" 2>&1 | head -5
stop_server
