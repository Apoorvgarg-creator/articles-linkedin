"""Turn `kubectl get certificates -o json` into a small table of what cert-manager computed."""
import json, sys
from datetime import datetime

def t(s):
    return datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ")

def d(td):
    return f"{td.total_seconds() / 86400:6.2f}d"

items = json.load(open(sys.argv[1]))["items"]
order = {"classic": 0, "classic64": 1, "tlsserver": 2, "shortlived": 3}
cfgo = {"default": 0, "rb720h": 1, "rb1440h": 2, "pct33": 3}
rows = []
for c in items:
    name = c["metadata"]["name"]
    prof, cfg = name.split("-", 1)
    s, sp = c["status"], c["spec"]
    nb, na, rt = t(s["notBefore"]), t(s["notAfter"]), t(s["renewalTime"])
    setting = sp.get("renewBefore") or (f"{sp['renewBeforePercentage']}%" if "renewBeforePercentage" in sp else "(none)")
    rows.append((order[prof], cfgo[cfg], prof, setting, na - nb, rt - nb, na - rt, (rt - nb) / (na - nb)))
rows.sort()
print("spec.duration is not set on any Certificate. The ACME server picks the lifetime (its profile).")
print("lifetime = notAfter - notBefore of the ISSUED cert. renews at = status.renewalTime - notBefore.")
print()
print(f"{'profile':<11} {'setting':<9} {'lifetime':>9} {'renews at':>10} {'before expiry':>14} {'% of life':>10}")
for _, _, prof, setting, life, after, before, frac in rows:
    print(f"{prof:<11} {setting:<9} {d(life):>9} {d(after):>10} {d(before):>14} {frac*100:9.1f}%")
