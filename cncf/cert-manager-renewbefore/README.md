# cert-manager: a hardcoded `renewBefore` vs shorter Let's Encrypt certs

A Certificate with `renewBefore: 1440h` (60 days) renews a **64-day cert on day 4**, a **90-day cert on day 30**, and a **45-day cert on day 30** because cert-manager silently skips a `renewBefore` that is not shorter than the real cert. No error, no warning event, no log line.

Let's Encrypt moves its default from 90 to 64 days on 2027-02-10 and to 45 days on 2028-02-16 (the opt-in `tlsserver` profile is 45 days already). With ACME, the CA picks the lifetime, so this changes under your feet at your next renewal.

The `example/` folder runs the **real cert-manager v1.21.3 controller** against a throwaway Kubernetes API server and **Pebble** (Let's Encrypt's test ACME server) with four profiles that copy the Let's Encrypt lifetimes, and prints the `status.renewalTime` cert-manager computed.

## Key results (cert-manager v1.21.3, Pebble v2.10.3, kube-apiserver v1.37.3)

`spec.duration` is not set on any Certificate. "renews at" = `status.renewalTime - notBefore` of the issued cert.

| lifetime (ACME profile) | no renewBefore | `renewBefore: 720h` | `renewBefore: 1440h` | `renewBeforePercentage: 33` |
|---|---|---|---|---|
| 90d (classic today) | day 60.00 (66.7%) | day 60.00 (66.7%) | day 30.00 (33.3%) | day 60.30 (67.0%) |
| 64d (classic from 2027-02-10) | day 42.67 (66.7%) | day 34.00 (53.1%) | **day 4.00 (6.2%)** | day 42.88 (67.0%) |
| 45d (tlsserver now, classic 2028) | day 30.00 (66.7%) | day 15.00 (33.3%) | **day 30.00 (66.7%), renewBefore skipped** | day 30.15 (67.0%) |
| 6.67d (shortlived, 160h) | day 4.44 (66.7%) | day 4.44, skipped | day 4.44, skipped | day 4.47 (67.0%) |

- The same `renewBefore` is **not monotonic**: 64d renews on day 4, the shorter 45d renews on day 30.
- `renewBeforePercentage: 33` renews at 67% of every lifetime. No `renewBefore` at all renews at 2/3.
- `example/out/silence-check.txt`: events for the 45d/1440h Certificate are only `Issuing`, `Generated`, `Requested`, `Issuing`. Controller log lines (at `--v=2`) mentioning renewBefore: **0**.
- `example/out/requested-durations.txt`: every CertificateRequest has no `spec.duration`. The ACME server picked the lifetime.
- `calc/` calls cert-manager's own `pki.RenewalTime` (v1.21.3) and prints the same 16 numbers (`example/out/calc.txt`).
- Ran 4 times; `out/summary.txt` identical each time (`example/run-hashes.txt`).

Derived (arithmetic, not measured over several cycles): renewing on day 4 of a 64-day cert is about 16 renewals per 64 days; the default is about 1.5.

## Run it

```bash
cd example
./run.sh              # first run downloads/builds into bin/ (a few minutes), then about 4 minutes
cat out/summary.txt
(cd calc && go run .) # no cluster: same math with cert-manager's own function
```

Linux x86_64. Needs git, curl, sha256sum, openssl, python3 and Go 1.26+. No Docker, no kind, no internet after the first build.

What `run.sh` does:

1. Downloads official kube-apiserver/kubectl v1.37.3 and etcd v3.7.4 (sha256 checked). Clones cert-manager at tag `v1.21.3` and builds the controller; copies its CRDs. Installs Pebble v2.10.3. Builds `fakedns/`.
2. Starts etcd and kube-apiserver on 127.0.0.1 with a **fake demo token** (`fake-demo-token`) and `AlwaysAllow`. Never use those settings outside a demo. Everything lives in a temp dir that is deleted on exit.
3. Starts Pebble on `localhost:14000` with a fresh throwaway TLS cert and four profiles: `classic` 90d, `classic64` 64d, `tlsserver` 45d, `shortlived` 160h. `PEBBLE_VA_ALWAYS_VALID=1`, so Pebble does not check DNS itself.
4. Starts `fakedns` on 127.0.0.1:5353: a tiny DNS server that accepts RFC 2136 updates for TXT records and answers SOA/TXT, so cert-manager's own DNS01 self-check passes.
5. Runs the cert-manager controller out of cluster (`--kubeconfig`, `--dns01-recursive-nameservers=127.0.0.1:5353 --dns01-recursive-nameservers-only`).
6. Creates one ACME Issuer per profile (`spec.acme.profile`, DNS01 via `rfc2136`) and 4 Certificates per Issuer (16 total), waits for Ready, and writes `out/`.

## The rule, from the source

`pkg/util/pki/renewaltime.go` (v1.21.3) measures the issued cert, `actualDuration := notAfter.Sub(notBefore)`, then:

```go
if renewBefore != nil && renewBefore.Duration > 0 && renewBefore.Duration < actualDuration {
    return renewBefore.Duration
} else if renewBeforePercentage != nil && *renewBeforePercentage > 0 && *renewBeforePercentage < 100 {
    return time.Duration(float64(actualDuration) * float64(*renewBeforePercentage) / 100)
}
return actualDuration / 3
```

renewal time = `notAfter - that`, truncated to the second.

## The fix

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: shop
spec:
  secretName: shop-tls
  dnsNames: [shop.example.com]
  issuerRef:
    name: letsencrypt
    kind: ClusterIssuer
  renewBeforePercentage: 33   # instead of renewBefore: 1440h
```

Or remove `renewBefore` and keep the 2/3 default. `renewBefore` and `renewBeforePercentage` are mutually exclusive.

Find hardcoded values:

```bash
kubectl get certificates -A -o yaml | grep renewBefore:
kubectl get ingress -A -o yaml | grep cert-manager.io/renew-before   # ingress-shim annotation
```

## Gotchas

- **The CA picks the lifetime with ACME.** cert-manager sends no notAfter unless `spec.acme.enableDurationFeature: true`, and its own field docs say servers like Let's Encrypt do not support it. `spec.duration` does not change what Let's Encrypt issues.
- **renewBefore >= real lifetime is skipped silently.** cert-manager falls through to `renewBeforePercentage`, then to 2/3. No event, no condition, no log line.
- **The apply-time check cannot catch it.** The webhook checks `renewBefore < spec.duration`, and `spec.duration` defaults to 90 days. It never sees the issued cert. (This demo runs without the webhook; this point is from `internal/apis/certmanager/validation/certificate.go`.)
- **renewBefore just under the lifetime is worse.** It is honored and renews almost immediately after issuance. Example from the same math: 1500h on a 64-day cert renews after 1.5 days. The cert-manager docs recommend `renewBeforePercentage` "to prevent renewal loops in case the actual duration is less than expected."
- **The 720h case is fine but drifts.** 720h renews at 66.7% of 90d, 53.1% of 64d and 33.3% of 45d.
- **Cost of early renewals.** Each renewal is a new ACME order, a new private key by default (`rotationPolicy: Always` since v1.18), a Secret update and possibly a pod reload. Let's Encrypt is cutting authorization reuse to 10 days (2027-02-10) and 7 hours (2028-02-16), so more renewals need a fresh DNS or HTTP challenge.
- **Rate limits will not warn you either.** Day-4 renewals stay under the 5-per-7-days limit for an exact set of names. ARI renewals are exempt from all Let's Encrypt rate limits.
- **ARI.** cert-manager v1.21 has experimental ARI support behind the Alpha `ACMEUseARI` feature gate (default off). With an ARI window, the renewal time comes from the CA's window instead of renewBefore. Not tested here.
- **spec.renewal windows** (v1.21) move the time into a cron window after this calculation. Not tested here.

## Limits

- Pebble, not real Let's Encrypt. The lifetimes copy Let's Encrypt's published profiles (Pebble sets notAfter = notBefore + period - 1s).
- No cert-manager webhook, no cainjector, no nodes. The controller runs as a local process.
- `status.renewalTime` is what cert-manager scheduled. I did not wait 4 days to watch the renewal happen.

## Files (all under `example/`)

- `run.sh`: the whole demo. `summarize.py`: turns `kubectl get certificates -o json` into `out/summary.txt`.
- `manifests/issuer.tmpl.yaml`, `manifests/certificate.tmpl.yaml`: templates (PROFILE, NAME, EXTRA replaced per case).
- `fakedns/`: the tiny RFC 2136 + TXT DNS server (Go, miekg/dns).
- `calc/`: Go program calling `pki.RenewalTime` from cert-manager v1.21.3.
- `out/`: real output: `summary.txt`, `calc.txt`, `openssl-dates.txt`, `requested-durations.txt`, `silence-check.txt`, `versions.txt`.
