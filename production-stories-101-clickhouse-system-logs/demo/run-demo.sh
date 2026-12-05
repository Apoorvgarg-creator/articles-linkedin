#!/usr/bin/env bash
# Full demo on one ClickHouse version. Usage:
#   BIN=/path/to/clickhouse STOCK=/path/with/that/versions/config.xml+users.xml VER=26.8 ./run-demo.sh
# STOCK must hold the stock config.xml and users.xml of the SAME version (from the ClickHouse repo,
# programs/server/). Scratch data goes to /tmp/ch-logs-demo/$VER. Takes about 4 minutes.
set -u
: "${BIN:?set BIN}" "${STOCK:?set STOCK}" "${VER:?set VER}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
D="$REPO_DIR"
h() { echo; echo "=== $*"; }

h "0. version"
fresh_dir; start_server
sql "SELECT version()"

h "1. fresh stock server, nothing run yet: which log tables exist?"
sqlf "$D/sql/05_log_tables_present.sql"
echo "(nothing above: the log tables are created on first write, not at start)"

h "2. a tiny app: 1 table (app.events), 30 insert batches, 400 reads, 5 failing queries"
source "$D/demo/workload.sh"
sqlf "$D/sql/01_size_audit.sql"
echo "--- diary vs data (this tiny demo, ~30 seconds old):"
sqlf "$D/sql/02_system_vs_app.sql"
echo "--- TTL on each log table (stock config):"
sqlf "$D/sql/04_ttl_status.sql"

h "3. idle for 120 seconds: does an idle server still write its diary?"
snap() { sql "SYSTEM FLUSH LOGS; SELECT \`table\`, sum(rows) AS rows FROM system.parts WHERE active AND database='system' GROUP BY \`table\` ORDER BY \`table\` FORMAT TSV"; }
snap > /tmp/ch-logs-demo/$VER/idle0.tsv; sleep 120; snap > /tmp/ch-logs-demo/$VER/idle1.tsv
echo "table  rows_added_in_120s_idle (tiny: our own two snapshot queries add a few query_log rows)"
join -t $'\t' /tmp/ch-logs-demo/$VER/idle0.tsv /tmp/ch-logs-demo/$VER/idle1.tsv | awk -F'\t' '{d=$3-$2; if (d>0) printf "%-28s %d\n",$1,d}' | sort -k2 -nr
echo "--- trace_log rows with no query attached, by type, since the server started (workload + idle):"
sql "SELECT trace_type, count() FROM system.trace_log WHERE query_id = '' GROUP BY trace_type ORDER BY 2 DESC FORMAT TSV"

h "4. a TTL really deletes rows (demo-only 20 second TTL on text_log, same mechanism as 7 days)"
fresh_dir; add_conf "$D/demo/local.d/ttl-20-seconds.xml"; start_server
sleep 3; sql "SYSTEM FLUSH LOGS"
sql "SELECT 'text_log live table TTL', extract(engine_full, ' TTL (.*?) SETTINGS') FROM system.tables WHERE database='system' AND name='text_log' FORMAT TSV"
sql "SELECT 'rows older than 20s before waiting', countIf(event_time < now() - 20), 'total', count() FROM system.text_log FORMAT TSV"
sleep 25
sql "SELECT 'rows older than 20s, 25s later, before any merge', countIf(event_time < now() - 20), 'total', count() FROM system.text_log FORMAT TSV"
sql "OPTIMIZE TABLE system.text_log FINAL"
sql "SELECT 'rows older than 20s after OPTIMIZE FINAL (TTL merge)', countIf(event_time < now() - 20), 'total', count() FROM system.text_log FORMAT TSV"
sql "SELECT 'why: merge_with_ttl_timeout (seconds) default', value FROM system.merge_tree_settings WHERE name='merge_with_ttl_timeout' FORMAT TSV"

h "5. the real 7-day config: tables get renamed, old copies stay"
fresh_dir; start_server; source "$D/demo/workload.sh"
echo "--- size of the system log tables BEFORE the config change:"
sql "SELECT formatReadableSize(sum(data_compressed_bytes)) FROM system.parts WHERE active AND database='system'"
stop_server
add_conf "$D/config.d/10-ttl-system-logs.xml"; start_server
sleep 3; sql "SELECT 1" >/dev/null; sql "SYSTEM FLUSH LOGS"
echo "--- TTL on each log table now:"
sqlf "$D/sql/04_ttl_status.sql"
echo "--- the old copies (still on disk, no TTL):"
sqlf "$D/sql/03_rotated_copies.sql"
echo "--- how the old copy is defined (note table_readonly):"
sql "SELECT name, engine_full FROM system.tables WHERE database='system' AND name IN ('trace_log','trace_log_0') FORMAT TSV" 2>&1

h "6. cleanup: TRUNCATE vs DROP on an old copy"
sql "TRUNCATE TABLE system.text_log_0" 2>&1 | head -2
echo "--- generated DROP statements (sql/06_cleanup_rotated.sql):"
sqlf "$D/sql/06_cleanup_rotated.sql"
for t in $(sql "SELECT name FROM system.tables WHERE database='system' AND match(name,'_log_[0-9]+\$') FORMAT TSV"); do sql "DROP TABLE system.\`$t\` SYNC"; done
echo "--- old copies left:"
sqlf "$D/sql/03_rotated_copies.sql"; echo "(none above = all gone)"
echo "--- TRUNCATE on a LIVE log table works:"
sql "TRUNCATE TABLE system.part_log"; sql "SELECT 'part_log rows after TRUNCATE', count() FROM system.part_log FORMAT TSV"

h "7. what you lose: the two questions query_log answers"
source "$D/demo/workload.sh" >/dev/null 2>&1
sqlf "$D/sql/07_what_i_would_lose.sql"
echo "--- now TRUNCATE query_log (history gone, server fine):"
sql "TRUNCATE TABLE system.query_log"
sqlf "$D/sql/07_what_i_would_lose.sql"; echo "(nothing above = both questions now unanswerable)"
echo "--- the app is untouched:"
sql "SELECT count() FROM app.events"

h "8. does ClickHouse need the logs to run? remove EVERY log section, restart, use the app"
stop_server
python3 - "$BASE/conf/config.xml" "$BASE/conf/config.d/90-disable-all-logs.xml" <<'PY'
import re, sys
s = re.sub(r'<!--.*?-->', '', open(sys.argv[1]).read(), flags=re.S)
names = [n for n in re.findall(r'^\s{4}<(\w+_log)>', s, flags=re.M)]
open(sys.argv[2], 'w').write('<clickhouse>\n' + ''.join(f'    <{n} remove="remove"/>\n' for n in names) + '</clickhouse>\n')
print('sections removed:', len(names), ' '.join(names))
PY
start_server
sql "INSERT INTO app.events SELECT now(), 1, 'x', 'y' FROM numbers(100000)"
sql "SELECT count() FROM app.events"
sql "OPTIMIZE TABLE app.events FINAL"
sql "ALTER TABLE app.events UPDATE payload = 'z' WHERE user_id = 1 SETTINGS mutations_sync = 2"
sql "SELECT 'rows with payload z', count() FROM app.events WHERE payload = 'z' FORMAT TSV"
sql "SYSTEM FLUSH LOGS"; echo "SYSTEM FLUSH LOGS: ok"
sql "SELECT 'newest query_log row, a log that was removed from config', max(event_time), 'now', now() FROM system.query_log FORMAT TSV" 2>&1 | head -2
echo "--- server errors in its own error log mentioning a failed flush:"
grep -c "Failed to flush system log" "$BASE/server.err.log" || true
echo "--- removing a section does NOT drop the table: it stays on disk, frozen (newest row is old):"
sql "SELECT max(event_time), now() FROM merge('system', '^metric_log') FORMAT TSV" 2>&1 | head -2
echo "--- now drop query_log and metric_log by hand and ask for them (this is what the built-in /dashboard does for metric_log):"
sql "DROP TABLE system.query_log SYNC; DROP TABLE system.metric_log SYNC" 2>&1 | head -2
sql "SELECT count() FROM system.query_log" 2>&1 | head -2 | cut -c1-200
sql "SELECT count() FROM merge('system', '^metric_log')" 2>&1 | head -2 | cut -c1-200
echo "--- and the app still works:"
sql "SELECT count() FROM app.events; INSERT INTO app.events SELECT now(), 2, 'x', 'y' FROM numbers(10); SELECT count() FROM app.events"

h "9. a second kind of disable: the user-level setting log_queries=0 (docs: query_log)"
stop_server; rm_conf 90-disable-all-logs.xml; start_server
sql "SYSTEM FLUSH LOGS; SELECT count() FROM system.query_log WHERE query LIKE '%marker_A%' FORMAT TSV"
sql "SELECT 'marker_A'" >/dev/null
sql "SET log_queries = 0; SELECT 'marker_B'" >/dev/null
ch --log_queries=0 --query "SELECT 'marker_C'" >/dev/null
sql "SYSTEM FLUSH LOGS"
sql "SELECT 'A (log_queries=1)', countIf(query LIKE '%''marker_A''%'), 'B (SET log_queries=0)', countIf(query LIKE '%''marker_B''%'), 'C (client flag log_queries=0)', countIf(query LIKE '%''marker_C''%') FROM system.query_log WHERE event_date = today() AND type='QueryFinish' AND query NOT LIKE '%countIf%' FORMAT TSV"
stop_server
echo; echo "DONE $VER"
