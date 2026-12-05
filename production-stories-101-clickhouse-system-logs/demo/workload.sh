#!/usr/bin/env bash
# A small, honest "app": one table (app.events), a few batches of inserts, a few hundred queries.
# Needs lib.sh sourced first (for sql/ch).
sql "CREATE DATABASE IF NOT EXISTS app;
     CREATE TABLE IF NOT EXISTS app.events
     (
         event_time DateTime, user_id UInt32, event_name LowCardinality(String), payload String
     ) ENGINE = MergeTree ORDER BY (event_name, event_time);"
# 30 insert batches of 10,000 rows -> 30 small parts -> background merges (part_log rows)
for i in $(seq 1 30); do
  sql "INSERT INTO app.events SELECT now() - number, rand() % 5000,
         arrayElement(['view','click','buy','scroll','login'], 1 + rand() % 5),
         randomPrintableASCII(40) FROM numbers(10000);" >/dev/null
done
# 400 small reads
for i in $(seq 1 400); do
  sql "SELECT count(), uniq(user_id) FROM app.events WHERE event_name = 'buy' AND user_id = $((i % 5000));" >/dev/null
done
# 5 queries that fail on purpose (query_log keeps the error)
for i in 1 2 3 4 5; do sql "SELECT no_such_column FROM app.events;" >/dev/null 2>&1 || true; done
sql "SYSTEM FLUSH LOGS;" >/dev/null
