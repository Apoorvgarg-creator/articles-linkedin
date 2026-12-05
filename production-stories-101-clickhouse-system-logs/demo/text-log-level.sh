#!/usr/bin/env bash
# How much does text_log shrink if you keep only "information" and above?
# Same workload, same version, only the <level> differs.
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
for mode in trace information; do
  echo; echo "=== text_log level = $mode"
  fresh_dir
  [ "$mode" = information ] && add_conf "$D/config.d/20-text-log-level.xml"
  start_server
  source "$D/demo/workload.sh"
  sql "SELECT level, count() AS rows FROM system.text_log GROUP BY level ORDER BY rows DESC FORMAT TSV"
  sql "SELECT 'text_log total', sum(rows), formatReadableSize(sum(data_compressed_bytes)), formatReadableSize(sum(data_uncompressed_bytes)) FROM system.parts WHERE active AND database='system' AND \`table\`='text_log' FORMAT TSV"
  sql "SELECT 'any text_log_N copy?', count() FROM system.tables WHERE database='system' AND match(name,'^text_log_[0-9]+\$') FORMAT TSV"
  stop_server
done
