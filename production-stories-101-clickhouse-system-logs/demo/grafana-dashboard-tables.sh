#!/usr/bin/env bash
# Which system tables do the Grafana ClickHouse plugin's bundled dashboards read? (needs curl + python3, no server)
set -eu
TAG="${TAG:-v4.25.0}"
for f in query-analysis data-analysis cluster-analysis system-dashboards; do
  curl -sSL "https://raw.githubusercontent.com/grafana/clickhouse-datasource/$TAG/src/dashboards/$f.json" -o "/tmp/grafana-$f.json"
done
python3 - <<'PY'
import json,re,collections
for f in ['query-analysis','data-analysis','cluster-analysis','system-dashboards']:
    d=json.load(open('/tmp/grafana-%s.json'%f)); qs=[]
    def walk(o):
        if isinstance(o,dict):
            for k,v in o.items():
                if k=='rawSql' and isinstance(v,str): qs.append(v)
                else: walk(v)
        elif isinstance(o,list):
            for x in o: walk(x)
    walk(d); c=collections.Counter()
    for q in qs:
        for m in set(re.findall(r'system\.(\w+)',q)): c[m]+=1
        for m in set(re.findall(r"merge\('system',\s*'([^']+)'",q)): c['merge:'+m]+=1
        if '${query_log}' in q: c['query_log(variable, default system.query_log)']+=1
    print('%s | title=%s | panel queries=%d | %s'%(f,d.get('title'),len(qs),dict(c)))
PY
