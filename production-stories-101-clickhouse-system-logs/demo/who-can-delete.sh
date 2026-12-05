#!/usr/bin/env bash
# Are system logs tamper-proof? Who can TRUNCATE system.query_log? (relevant to "protect the logs" controls)
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
fresh_dir; start_server || exit 1
for i in 1 2 3; do sql "SELECT $i /* evidence */" >/dev/null; done; sql "SYSTEM FLUSH LOGS"
sql "CREATE USER auditor IDENTIFIED WITH no_password; GRANT SELECT ON system.query_log TO auditor;"
echo "=== 1. rows before:"; sql "SELECT count() FROM system.query_log WHERE query LIKE '%/* evidence */%' FORMAT TSV"
echo "=== 2. read-only user 'auditor' tries TRUNCATE:"
"$BIN" client --port $PORT --user auditor --query "TRUNCATE TABLE system.query_log" 2>&1 | head -2 | cut -c1-200
echo "=== 3. the stock 'default' user (full access on this demo server) runs the same TRUNCATE:"
sql "TRUNCATE TABLE system.query_log; SELECT count() FROM system.query_log FORMAT TSV"
stop_server
