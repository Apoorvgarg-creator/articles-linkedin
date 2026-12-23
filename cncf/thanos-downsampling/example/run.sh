#!/usr/bin/env bash
# Reproducible demo: does a 45s spike survive Thanos downsampling when you zoom out?
# Needs: bash, curl, tar, python3, Go (to build the generator). Linux amd64.
set -euo pipefail
cd "$(dirname "$0")"
HERE="$PWD"
VERSION=0.42.5
BIN="$HERE/bin"
WORK="${WORK:-/tmp/thanos-downsampling-demo}"

mkdir -p "$BIN"
if [ ! -x "$BIN/thanos" ]; then
  echo "downloading thanos v$VERSION"
  curl -sSL -o "$BIN/thanos.tar.gz" "https://github.com/thanos-io/thanos/releases/download/v$VERSION/thanos-$VERSION.linux-amd64.tar.gz"
  curl -sSL -o "$BIN/sha256sums.txt" "https://github.com/thanos-io/thanos/releases/download/v$VERSION/sha256sums.txt"
  want=$(grep "thanos-$VERSION.linux-amd64.tar.gz" "$BIN/sha256sums.txt" | cut -d' ' -f1)
  got=$(sha256sum "$BIN/thanos.tar.gz" | cut -d' ' -f1)
  [ "$want" = "$got" ] || { echo "sha256 mismatch"; exit 1; }
  tar -xzf "$BIN/thanos.tar.gz" -C "$BIN" --strip-components=1 "thanos-$VERSION.linux-amd64/thanos"
fi
(cd gen && go build -o "$BIN/gen" .)
echo "thanos: $("$BIN/thanos" --version 2>&1 | head -1 | sed 's/^ *//')"

# Fresh work dir every run.
rm -rf "$WORK"; mkdir -p "$WORK/bucket"
cat > "$WORK/bucket.yml" <<EOF
type: FILESYSTEM
config:
  directory: $WORK/bucket
EOF

echo "== 1. write one raw block (12 days, 15s scrapes, one 45s spike at 96)"
"$BIN/gen" -out "$WORK/bucket" -days 12 | sed -E 's/^block [0-9A-Z]+: /block: /'

echo "== 2. thanos compact: downsample raw -> 5m -> 1h"
"$BIN/thanos" compact --data-dir="$WORK/compact" --objstore.config-file="$WORK/bucket.yml" \
  --consistency-delay=0s --http-address=127.0.0.1:19902 > "$WORK/compact.log" 2>&1
grep -o 'msg="start [a-z]* pass of downsampling"' "$WORK/compact.log" || true
python3 - "$WORK/bucket" <<'PY'
import json, os, sys
root = sys.argv[1]
rows = []
for d in os.listdir(root):
    p = os.path.join(root, d, "meta.json")
    if os.path.exists(p):
        m = json.load(open(p))
        rows.append((m["thanos"]["downsample"]["resolution"], m["stats"]["numSamples"], (m["maxTime"] - m["minTime"]) / 3600000))
for res, n, h in sorted(rows):
    print("block resolution=%-4s samples=%-7d range=%.1fh" % ({0: "raw", 300000: "5m", 3600000: "1h"}[res], n, h))
PY

echo "== 3. start thanos store + thanos query --query.auto-downsampling"
"$BIN/thanos" store --data-dir="$WORK/store" --objstore.config-file="$WORK/bucket.yml" \
  --grpc-address=127.0.0.1:19911 --http-address=127.0.0.1:19912 --log.level=debug > "$WORK/store.log" 2>&1 &
STORE=$!
"$BIN/thanos" query --query.auto-downsampling \
  --endpoint.sd-config="endpoints: [{address: '127.0.0.1:19911'}]" \
  --grpc-address=127.0.0.1:19914 --http-address=127.0.0.1:19913 > "$WORK/query.log" 2>&1 &
QUERY=$!
trap 'kill $STORE $QUERY 2>/dev/null || true; wait 2>/dev/null || true' EXIT

for i in $(seq 1 60); do
  n=$(curl -s "http://127.0.0.1:19913/api/v1/series?match[]=worker_cpu_percent&start=1796083200&end=1797120000" | grep -c checkout-worker || true)
  [ "$n" -gt 0 ] && break
  sleep 0.5
done

echo "== 4. query_range over Dec 6 2026 00:00 -> Dec 7 00:00 UTC, the day of the spike"
python3 query.py "http://127.0.0.1:19913" "$WORK/store.log"
