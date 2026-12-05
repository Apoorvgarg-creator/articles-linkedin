#!/usr/bin/env bash
# GDPR angle: does a literal value in a query end up in the log tables? And does query_masking_rules hide it?
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
show() { sql "SYSTEM FLUSH LOGS; SELECT 'query_log' AS tbl, countIf(query LIKE '%jane.doe@example.com%') AS has_email, countIf(query LIKE '%[email hidden]%') AS masked FROM system.query_log WHERE query LIKE '%/* pii */%' UNION ALL SELECT 'text_log', countIf(message LIKE '%jane.doe@example.com%'), countIf(message LIKE '%[email hidden]%') FROM system.text_log WHERE message LIKE '%/* pii */%' FORMAT TSVWithNames"; }
echo "=== 1. stock server: run  SELECT 'jane.doe@example.com' /* pii */"
fresh_dir; start_server || exit 1
sql "SELECT 'jane.doe@example.com' /* pii */" >/dev/null; show
stop_server
echo "=== 2. same query with query_masking_rules (hide emails) in config"
fresh_dir; cp "$D/demo/local.d/70-masking.xml" "$BASE/conf/config.d/"; start_server || exit 1
sql "SELECT 'jane.doe@example.com' /* pii */" >/dev/null; show
stop_server
