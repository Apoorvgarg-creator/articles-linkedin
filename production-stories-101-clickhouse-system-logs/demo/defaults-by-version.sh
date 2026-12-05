#!/usr/bin/env bash
# Default of the global profiler per version, read with clickhouse-local (no server needed).
# Usage: BINDIR=/dir/with/bin-<ver> VERSIONS="24.8 25.8 25.9 25.10 26.8" ./defaults-by-version.sh
# '[]' = this version has no such setting. '0' = setting exists but is off. 10000000000 = every 10 s.
for V in ${VERSIONS:?}; do
  "$BINDIR/bin-$V" local --query "SELECT version() AS version, groupArray(value) AS global_profiler_real_time_period_ns FROM system.server_settings WHERE name = 'global_profiler_real_time_period_ns' FORMAT TSV"
done
