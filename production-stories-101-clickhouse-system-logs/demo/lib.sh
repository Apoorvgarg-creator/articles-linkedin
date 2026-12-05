#!/usr/bin/env bash
# Helpers for the demo. Source this file; it needs: BIN (path to a clickhouse binary),
# VER (label such as 26.8), STOCK (folder with that version's stock config.xml + users.xml).
# Scratch data lives under $BASE (default /tmp/ch-logs-demo/$VER), never in the repo.
set -u
DEMO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$DEMO_DIR")"
BASE="${BASE:-/tmp/ch-logs-demo/${VER}}"
PORT=19000

ch()  { "$BIN" client --port $PORT --host 127.0.0.1 "$@"; }
sql() { ch --multiquery --query "$1"; }
sqlf() { ch --multiquery < "$1"; }

fresh_dir() {   # new empty server folder with the stock config for this version
  stop_server 2>/dev/null || true
  rm -rf "$BASE"; mkdir -p "$BASE"/{conf/config.d,data,tmp,user_files,format_schemas}
  cp "$STOCK/config.xml" "$STOCK/users.xml" "$BASE/conf/"
  sed "s#__BASE__#$BASE#g" "$DEMO_DIR/local.d/00-local.xml" > "$BASE/conf/config.d/00-local.xml"
}
add_conf() { cp "$1" "$BASE/conf/config.d/$(basename "$1")"; }
rm_conf()  { rm -f "$BASE/conf/config.d/$1"; }

start_server() {
  ( cd "$BASE" && setsid nohup "$BIN" server --config-file="$BASE/conf/config.xml" --pid-file="$BASE/ch.pid" </dev/null \
      > "$BASE/stdout.log" 2>&1 & )
  for i in $(seq 1 60); do
    if ! pgrep -f "config-file=$BASE/conf/config.xml" >/dev/null; then break; fi
    if ch --query "SELECT 1" >/dev/null 2>&1; then return 0; fi
    sleep 1
  done
  echo "server did not start; see $BASE/stdout.log" >&2; tail -20 "$BASE/stdout.log" >&2; return 1
}
stop_server() {
  if [ -f "$BASE/ch.pid" ]; then
    local pid; pid=$(cat "$BASE/ch.pid" 2>/dev/null || true)
    [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
    for i in $(seq 1 60); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -9 "$pid" 2>/dev/null || true
    rm -f "$BASE/ch.pid"
  fi
}
