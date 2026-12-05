#!/usr/bin/env bash
# Same checks on several ClickHouse versions. Usage:
#   VERSIONS="24.3 25.8 26.8" BINDIR=/dir/with/bin-<ver> STOCKDIR=/dir/with/<ver>/config.xml ./version-matrix.sh
# Each version needs its own binary (bin-<ver>) and its own stock config.xml + users.xml (STOCKDIR/<ver>/).
set -u
for V in ${VERSIONS:?}; do
  export BIN="$BINDIR/bin-$V" VER="$V" STOCK="$STOCKDIR/$V"
  source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
  D="$REPO_DIR"
  echo; echo "################ $($BIN --version | head -1)"
  fresh_dir; start_server || continue
  sql "CREATE DATABASE app; CREATE TABLE app.events (t DateTime, u UInt32) ENGINE = MergeTree ORDER BY t;
       INSERT INTO app.events SELECT now(), number FROM numbers(1000); SELECT count() FROM app.events" >/dev/null
  echo "-- idle 40 s so the 10-second global profiler (if this version has one) can fire"; sleep 40
  sql "SYSTEM FLUSH LOGS" >/dev/null
  echo "-- log tables that hold rows (stock config):"
  sql "SELECT groupArray(name) FROM (SELECT \`table\` AS name FROM system.parts WHERE active AND database='system' GROUP BY name HAVING sum(rows) > 0 ORDER BY name) FORMAT TSV"
  echo "-- text_log exists?  (24.8 made it default)"
  sql "SELECT count() FROM system.tables WHERE database='system' AND name='text_log' FORMAT TSV"
  echo "-- global_profiler_real_time_period_ns (server setting; absent = this version has no global profiler):"
  sql "SELECT groupArray(value) FROM system.server_settings WHERE name='global_profiler_real_time_period_ns' FORMAT TSV"
  echo "-- trace_log rows with NO query attached (global profiler samples), by type:"
  sql "SELECT trace_type, count() FROM system.trace_log WHERE query_id = '' GROUP BY trace_type FORMAT TSV"
  echo "-- TTL of query_log and text_log in stock config:"
  sql "SELECT name, if(position(engine_full,' TTL ')>0,'has TTL','no TTL') FROM system.tables WHERE database='system' AND name IN ('query_log','text_log') ORDER BY name FORMAT TSV"
  before=$(sql "SELECT arrayStringConcat(groupArray(name),',') FROM (SELECT name FROM system.tables WHERE database='system' AND engine='MergeTree' ORDER BY name)")
  stop_server; add_conf "$D/config.d/10-ttl-system-logs.xml"; start_server
  sql "SELECT 1" >/dev/null; sleep 2; sql "SELECT 1" >/dev/null; sleep 3; sql "SYSTEM FLUSH LOGS" >/dev/null
  echo "-- after adding config.d/10-ttl-system-logs.xml and restarting:"
  echo "   tables that did not exist before and are not _N copies (a section in config turns a log ON):"
  sql "SELECT arrayStringConcat(groupArray(name),',') FROM (SELECT name FROM system.tables WHERE database='system' AND engine='MergeTree' AND NOT match(name,'_log_[0-9]+\$') AND NOT has(splitByChar(',','$before'), name) ORDER BY name) FORMAT TSV"
  echo "   renamed old copies:"
  sql "SELECT arrayStringConcat(groupArray(name),',') FROM (SELECT name FROM system.tables WHERE database='system' AND match(name,'_log_[0-9]+\$') ORDER BY name) FORMAT TSV"
  echo "   is the old text_log_0 / query_log_0 read-only?  (table_readonly appears in its definition)"
  sql "SELECT name, position(engine_full,'table_readonly')>0 FROM system.tables WHERE database='system' AND name IN ('query_log_0','text_log_0') ORDER BY name FORMAT TSV"
  echo "   TRUNCATE on old copy query_log_0:"
  sql "TRUNCATE TABLE system.query_log_0" 2>&1 | head -2 | cut -c1-200; echo "   (no text above = it worked)"
  stop_server
  # does this version support the newer global <system_tables> section?
  fresh_dir
  printf '<clickhouse><system_tables><ttl>event_date + INTERVAL 7 DAY DELETE</ttl></system_tables></clickhouse>\n' > "$BASE/conf/config.d/20-system-tables-global.xml"
  if start_server >/dev/null 2>&1; then
    sql "SELECT 1" >/dev/null; sleep 2; sql "SELECT 1" >/dev/null; sleep 3; sql "SYSTEM FLUSH LOGS" >/dev/null
    echo "-- <system_tables><ttl> section: server STARTED. TTL on query_log:"
    sql "SELECT if(position(engine_full,' TTL ')>0,'TTL applied','no TTL (section ignored)') FROM system.tables WHERE database='system' AND name='query_log' FORMAT TSV"
  else
    echo "-- <system_tables><ttl> section: server REFUSED to start:"; grep -o "Unknown element 'system_tables'" "$BASE/server.err.log" | head -1
  fi
  stop_server
done
