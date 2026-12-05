#!/usr/bin/env bash
# Which system tables do the built-in /dashboard charts read? Counted from system.dashboards on a real server.
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
fresh_dir; start_server
sql "SELECT dashboard,
            count() AS charts,
            countIf(position(query, '^metric_log') > 0)              AS read_metric_log,
            countIf(position(query, 'asynchronous_metric_log') > 0)  AS read_asynchronous_metric_log,
            countIf(position(query, 'query_log') > 0)                AS read_query_log
     FROM system.dashboards GROUP BY dashboard ORDER BY dashboard FORMAT TSVWithNames"
sql "SELECT 'Overview chart example:', replaceRegexpAll(query, '\\\\\\\\n', ' ') FROM system.dashboards WHERE dashboard = 'Overview' AND title = 'Queries/second' FORMAT TSV"
stop_server
