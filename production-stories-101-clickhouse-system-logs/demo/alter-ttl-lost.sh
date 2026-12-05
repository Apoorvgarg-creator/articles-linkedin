#!/usr/bin/env bash
# The wrong way: put a TTL on a system log table with ALTER instead of config. What happens?
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
ttl() { sql "SELECT name, if(position(engine_full,' TTL ')>0, extract(engine_full,' TTL (.*?)(?: SETTINGS .*)?\$'), '(none)') FROM system.tables WHERE database='system' AND match(name,'^text_log') ORDER BY name FORMAT TSV"; }
fresh_dir; start_server; source "$D/demo/workload.sh"
echo "=== 1. stock server:"; ttl
echo "=== 2. WRONG WAY (on purpose): ALTER TABLE system.text_log MODIFY TTL event_date + INTERVAL 7 DAY DELETE"
sql "ALTER TABLE system.text_log MODIFY TTL event_date + INTERVAL 7 DAY DELETE"; ttl
echo "=== 3. same process, a few more flushes (does the server notice the 'drift'?):"
for i in 1 2 3; do sql "SELECT 1" >/dev/null; sleep 8; sql "SYSTEM FLUSH LOGS"; done; ttl
echo "=== 4. restart the server (config.xml still has no <ttl> for text_log):"
stop_server; start_server; sql "SELECT 1" >/dev/null; sleep 3; sql "SYSTEM FLUSH LOGS"; ttl
echo "=== 5. how many rows are in the old copy, still on disk:"
sql "SELECT \`table\`, sum(rows) FROM system.parts WHERE active AND database='system' AND match(\`table\`,'^text_log') GROUP BY \`table\` ORDER BY \`table\` FORMAT TSV"
stop_server
