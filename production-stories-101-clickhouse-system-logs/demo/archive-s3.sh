#!/usr/bin/env bash
# Archive options with an S3-compatible store (a local moto server on :19500, NOT real AWS):
#  A. one-shot export: INSERT INTO FUNCTION s3(...) SELECT ... FROM system.query_log, read it back
#  B. what a broken archive target does to the local log (MV -> S3 table pointing at a dead endpoint)
# Needs: moto_server on 127.0.0.1:19500 with buckets "audit" and "coldtier".
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
S3=http://127.0.0.1:19500
burst() { for i in $(seq 1 20); do sql "SELECT $i /* marker_$1 */" >/dev/null; done; sql "SYSTEM FLUSH LOGS"; }
fresh_dir; start_server
burst A
echo "=== A1. one-shot export of finished queries to a Parquet object (selected columns, not SELECT *)"
sql "INSERT INTO FUNCTION s3('$S3/audit/query_log/2026-12-04.parquet', 'test', 'test', 'Parquet')
     SELECT event_time, user, query_id, toString(type) AS type, query, exception_code, exception, query_duration_ms
     FROM system.query_log WHERE type != 'QueryStart'"
echo "=== A2. read it back from the bucket"
sql "SELECT count(), countIf(query LIKE '%marker_A%') FROM s3('$S3/audit/query_log/*.parquet', 'test', 'test', 'Parquet') FORMAT TSV"
echo "=== A3. does plain SELECT * export work? (system.query_log has Map/Array/Enum columns)"
sql "INSERT INTO FUNCTION s3('$S3/audit/query_log/star.parquet', 'test', 'test', 'Parquet') SELECT * FROM system.query_log" 2>&1 | head -2 | cut -c1-200
echo "OK exit=$?"
echo "=== B1. healthy MV -> S3 table: 20 queries, how many land in system.query_log?"
sql "CREATE DATABASE audit;
CREATE TABLE audit.q_s3 (query_id String, query String) ENGINE = S3('$S3/audit/mv/q.ndjson','test','test','JSONEachRow') SETTINGS s3_create_new_file_on_insert=1;
CREATE MATERIALIZED VIEW audit.q_mv TO audit.q_s3 AS SELECT query_id, query FROM system.query_log;" 2>&1 | head -3
burst B
sql "SELECT count() FROM system.query_log WHERE query LIKE '%marker_B%' AND type='QueryFinish' FORMAT TSV"
echo "=== B2. same MV, but the S3 table points at a dead endpoint (nothing listens on :19599)"
sql "CREATE TABLE audit.q_dead (query_id String, query String) ENGINE = S3('http://127.0.0.1:19599/audit/q.ndjson','test','test','JSONEachRow');
DROP TABLE audit.q_mv;
CREATE MATERIALIZED VIEW audit.q_mv TO audit.q_dead AS SELECT query_id, query FROM system.query_log;"
burst C
sql "SELECT count() FROM system.query_log WHERE query LIKE '%marker_C%' AND type='QueryFinish' FORMAT TSV"
echo "=== B3. server's own flush-error counter (exists from 25.2):"
sql "SELECT event, value FROM system.events WHERE event = 'SystemLogErrorOnFlush' FORMAT TSV" 2>&1 | head -2
stop_server
