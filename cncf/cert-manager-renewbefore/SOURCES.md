# Sources

All read on 2026-12-09. Code references are pinned to cert-manager v1.21.3 (commit 925c22283de556172d48d96a165dc2fa27f7a6ff).

## Let's Encrypt
- Decreasing Certificate Lifetimes to 45 Days (Dec 2, 2025): https://letsencrypt.org/2025/12/02/from-90-to-45/
  Timeline: 2026-05-13 tlsserver -> 45d; 2027-02-10 classic -> 64d, 10-day authz reuse; 2028-02-16 classic -> 45d, 7-hour authz reuse.
- 64-Day Certificate Lifetimes Coming Feb 2027 (Oct 7, 2026): https://letsencrypt.org/2026/10/07/64-day-certs.html
  "renew at approximately 2/3 of the lifetime"; recommends ARI.
- Profiles: https://letsencrypt.org/docs/profiles/ (classic 90 days, tlsserver 45 days, shortlived 160 hours)
- Rate limits: https://letsencrypt.org/docs/rate-limits/ (5 per exact set of identifiers per 7 days; ARI renewals exempt)

## cert-manager source (v1.21.3)
- Renewal time: https://github.com/cert-manager/cert-manager/blob/v1.21.3/pkg/util/pki/renewaltime.go (`RenewalTime`, `desiredRenewalTime`)
- Callers: https://github.com/cert-manager/cert-manager/blob/v1.21.3/pkg/controller/certificates/readiness/readiness_controller.go and https://github.com/cert-manager/cert-manager/blob/v1.21.3/internal/controller/certificates/policies/checks.go
- Validation (renewBefore vs spec.duration): https://github.com/cert-manager/cert-manager/blob/v1.21.3/internal/apis/certmanager/validation/certificate.go (`ValidateDuration`)
- Defaults (90d duration, 5m minimum renewBefore): https://github.com/cert-manager/cert-manager/blob/v1.21.3/pkg/apis/certmanager/v1/const.go
- ACME issuer fields `enableDurationFeature`, `profile`: https://github.com/cert-manager/cert-manager/blob/v1.21.3/pkg/apis/acme/v1/types_issuer.go
- ARI feature gate `ACMEUseARI` (Alpha, default false): https://github.com/cert-manager/cert-manager/blob/v1.21.3/internal/controller/feature/features.go

## cert-manager docs and release notes
- Certificate resource, renewal: https://cert-manager.io/docs/usage/certificate/
- v1.18.0 (ACME profiles, rotationPolicy Always default): https://github.com/cert-manager/cert-manager/releases/tag/v1.18.0
- v1.21.0 (experimental ARI): https://github.com/cert-manager/cert-manager/releases/tag/v1.21.0

## Demo tools
- Pebble v2.10.3 (Let's Encrypt's test ACME server, supports profiles): https://github.com/letsencrypt/pebble
- Kubernetes v1.37.3 binaries: https://dl.k8s.io/release/v1.37.3/
- etcd v3.7.4: https://github.com/etcd-io/etcd/releases/tag/v3.7.4
