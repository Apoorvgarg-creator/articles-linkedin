#!/usr/bin/env bash
# Archive option: TTL ... TO VOLUME on a system log. Does the config <ttl> accept it, and do parts move to the S3 disk?
# The "cold" disk is a local moto S3 server (127.0.0.1:19500), not real AWS. TTL is 20 SECONDS for the demo only.
set -u
: "${BIN:?}" "${STOCK:?}" "${VER:?}"
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"; D="$REPO_DIR"
fresh_dir; sed "s#__BASE__#$BASE#g" "$D/demo/local.d/50-tier-demo.xml" > "$BASE/conf/config.d/50-tier-demo.xml"; mkdir -p "$BASE/disks"
start_server || exit 1
for i in $(seq 1 30); do sql "SELECT $i /* tier */" >/dev/null; done; sql "SYSTEM FLUSH LOGS"
echo "=== 1. table definition (TTL + storage policy):"
sql "SELECT extract(engine_full, ' TTL (.*?) SETTINGS'), extract(engine_full, 'storage_policy = ''([a-z_]+)''') FROM system.tables WHERE database='system' AND name='query_log' FORMAT TSV"
echo "=== 2. right after the flush: which disk holds the parts?"
sql "SELECT disk_name, count() AS parts, sum(rows) AS rows FROM system.parts WHERE active AND database='system' AND \`table\`='query_log' GROUP BY disk_name FORMAT TSV"
echo "=== 3. wait 60 s for the 20-second TTL move"; sleep 60
sql "SELECT disk_name, count() AS parts, sum(rows) AS rows FROM system.parts WHERE active AND database='system' AND \`table\`='query_log' GROUP BY disk_name FORMAT TSV"
echo "=== 4. can we still query the moved rows?"
sql "SELECT count() FROM system.query_log WHERE query LIKE '%/* tier */%' AND type='QueryFinish' FORMAT TSV"
echo "=== 5. objects now in the bucket:"
AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test /tmp/ch/venv-moto/bin/python - <<'PY'
import boto3
s=boto3.client('s3',endpoint_url='http://127.0.0.1:19500',region_name='us-east-1')
r=s.list_objects_v2(Bucket='coldtier',Prefix='chlogs/'); print(r.get('KeyCount',0),'objects under chlogs/')
PY
echo "=== 6. warnings or errors in the server log about the disk or TTL move:"
grep -ci "exception" "$BASE/server.err.log" 2>/dev/null || true
stop_server
