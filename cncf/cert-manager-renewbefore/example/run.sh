#!/usr/bin/env bash
# Local, throwaway demo: real cert-manager v1.21.3 controller + a local ACME server (Pebble)
# that issues SHORTER certs than cert-manager asks for, like Let's Encrypt profiles do.
# Then we read status.renewalTime that cert-manager computed for each Certificate.
# Nothing here talks to the internet except the one-time downloads/builds.
set -euo pipefail
cd "$(dirname "$0")"
K8S=v1.37.3
ETCD=v3.7.4
CM=v1.21.3
PEBBLE=v2.10.3
APIPORT=16443; ETCDPORT=23790; DNSADDR=127.0.0.1:5353

# 1. Binaries: official k8s/etcd (sha256 checked), cert-manager controller and Pebble built from tags.
mkdir -p bin
if [ ! -x bin/kube-apiserver ] || [ ! -x bin/kubectl ] || [ ! -x bin/etcd ]; then
  (cd bin
   for b in kube-apiserver kubectl; do
     curl -sfLO "https://dl.k8s.io/release/$K8S/bin/linux/amd64/$b"
     curl -sfL "https://dl.k8s.io/release/$K8S/bin/linux/amd64/$b.sha256" -o "$b.sha256"
     echo "$(cat "$b.sha256")  $b" | sha256sum -c -
     chmod +x "$b"
   done
   curl -sfLO "https://github.com/etcd-io/etcd/releases/download/$ETCD/etcd-$ETCD-linux-amd64.tar.gz"
   curl -sfL "https://github.com/etcd-io/etcd/releases/download/$ETCD/SHA256SUMS" -o etcd-SHA256SUMS
   grep "etcd-$ETCD-linux-amd64.tar.gz$" etcd-SHA256SUMS | sha256sum -c -
   tar xzf "etcd-$ETCD-linux-amd64.tar.gz" --strip-components=1 "etcd-$ETCD-linux-amd64/etcd")
fi
[ -d bin/src-cm ] || git clone -q --depth 1 --branch "$CM" https://github.com/cert-manager/cert-manager bin/src-cm
if [ ! -x bin/cert-manager-controller ]; then
  (cd bin/src-cm/cmd/controller && go build -ldflags "-X github.com/cert-manager/cert-manager/pkg/util.AppVersion=$CM -X github.com/cert-manager/cert-manager/pkg/util.AppGitCommit=$(git -C ../.. rev-parse HEAD)" -o ../../../cert-manager-controller .)
fi
[ -d manifests/crds ] || { mkdir -p manifests/crds; cp bin/src-cm/deploy/crds/*.yaml manifests/crds/; }
[ -x bin/pebble ] || GOBIN="$PWD/bin" go install "github.com/letsencrypt/pebble/v2/cmd/pebble@$PEBBLE"
[ -x bin/fakedns ] || (cd fakedns && go build -o ../bin/fakedns .)

# 2. Throwaway control plane. The token is a fake demo value for this local server only.
WORK=$(mktemp -d)
PIDS=()
cleanup() {
  for p in "${PIDS[@]}"; do kill "$p" 2>/dev/null || true; done
  sleep 2
  for p in "${PIDS[@]}"; do kill -9 "$p" 2>/dev/null || true; done
  wait 2>/dev/null || true
  if [ -n "${KEEP:-}" ]; then rm -rf /tmp/cm-debug; cp -r "$WORK" /tmp/cm-debug; fi
  rm -rf "$WORK"
}
trap cleanup EXIT
openssl genrsa -out "$WORK/sa.key" 2048 2>/dev/null
echo 'fake-demo-token,demo-admin,demo-admin,system:masters' > "$WORK/tokens.csv"
bin/etcd --data-dir "$WORK/etcd" --listen-client-urls "http://127.0.0.1:$ETCDPORT" \
  --advertise-client-urls "http://127.0.0.1:$ETCDPORT" --listen-peer-urls http://127.0.0.1:23800 \
  > "$WORK/etcd.log" 2>&1 & PIDS+=($!)
sleep 2
bin/kube-apiserver --etcd-servers="http://127.0.0.1:$ETCDPORT" --secure-port=$APIPORT --bind-address=127.0.0.1 \
  --cert-dir="$WORK/certs" --service-account-key-file="$WORK/sa.key" \
  --service-account-signing-key-file="$WORK/sa.key" --service-account-issuer=https://demo.invalid \
  --token-auth-file="$WORK/tokens.csv" --authorization-mode=AlwaysAllow \
  --service-cluster-ip-range=10.96.0.0/16 > "$WORK/apiserver.log" 2>&1 & PIDS+=($!)
cat > "$WORK/kubeconfig" <<KC
apiVersion: v1
kind: Config
clusters: [{name: demo, cluster: {server: "https://127.0.0.1:$APIPORT", insecure-skip-tls-verify: true}}]
users: [{name: demo, user: {token: fake-demo-token}}]
contexts: [{name: demo, context: {cluster: demo, user: demo}}]
current-context: demo
KC
export KUBECONFIG="$WORK/kubeconfig"
K=bin/kubectl
for _ in $(seq 1 60); do $K get --raw /readyz >/dev/null 2>&1 && break; sleep 1; done
for _ in $(seq 1 30); do $K get ns kube-system >/dev/null 2>&1 && break; sleep 1; done

# 3. cert-manager CRDs.
$K apply -f manifests/crds/ >/dev/null
$K wait --for=condition=Established crd --all --timeout=60s >/dev/null

# 4. Local ACME server. Profiles copy the Let's Encrypt lifetimes (90d today, 64d from Feb 2027,
#    45d tlsserver profile, 160h shortlived). TLS cert is generated fresh for localhost.
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
  -keyout "$WORK/pebble.key" -out "$WORK/pebble.crt" 2>/dev/null
cat > "$WORK/pebble.json" <<PJ
{"pebble": {"listenAddress": "127.0.0.1:14000", "managementListenAddress": "127.0.0.1:15000",
  "certificate": "$WORK/pebble.crt", "privateKey": "$WORK/pebble.key",
  "httpPort": 5002, "tlsPort": 5001, "ocspResponderURL": "", "externalAccountBindingRequired": false,
  "keyAlgorithm": "ecdsa", "retryAfter": {"authz": 1, "order": 1},
  "profiles": {
    "classic":    {"description": "90 days (Let's Encrypt default today)", "validityPeriod": 7776000},
    "classic64":  {"description": "64 days (Let's Encrypt default from 2027-02-10)", "validityPeriod": 5529600},
    "tlsserver":  {"description": "45 days (Let's Encrypt tlsserver profile)", "validityPeriod": 3888000},
    "shortlived": {"description": "160 hours (Let's Encrypt shortlived profile)", "validityPeriod": 576000}}}}
PJ
PEBBLE_VA_ALWAYS_VALID=1 PEBBLE_VA_NOSLEEP=1 PEBBLE_WFE_NONCEREJECT=0 PEBBLE_AUTHZREUSE=0 \
  bin/pebble -config "$WORK/pebble.json" -strict=false > "$WORK/pebble.log" 2>&1 & PIDS+=($!)
bin/fakedns -addr "$DNSADDR" > "$WORK/fakedns.log" 2>&1 & PIDS+=($!)
for _ in $(seq 1 30); do curl -s --cacert "$WORK/pebble.crt" https://localhost:14000/dir >/dev/null && break; sleep 1; done

# 5. The real cert-manager controller, running out-of-cluster against our API server.
bin/cert-manager-controller --kubeconfig="$WORK/kubeconfig" --leader-elect=false \
  --cluster-resource-namespace=kube-system --metrics-listen-address=127.0.0.1:19402 \
  --dns01-recursive-nameservers="$DNSADDR" --dns01-recursive-nameservers-only \
  --dns01-check-retry-period=2s --v=2 > "$WORK/controller.log" 2>&1 & PIDS+=($!)

# 6. One Issuer per ACME profile, then the same 4 Certificate configs against each Issuer.
$K create namespace shop >/dev/null
CABUNDLE=$(base64 -w0 < "$WORK/pebble.crt")
for prof in classic classic64 tlsserver shortlived; do
  sed -e "s/PROFILE/$prof/g" -e "s|CABUNDLE|$CABUNDLE|" manifests/issuer.tmpl.yaml | $K apply -f - >/dev/null
done
# config name -> extra spec line. spec.duration is NOT set, so cert-manager asks for its default 90d.
declare -A CFG=(
  [default]=""
  [rb720h]="renewBefore: 720h"
  [rb1440h]="renewBefore: 1440h"
  [pct33]="renewBeforePercentage: 33"
)
for prof in classic classic64 tlsserver shortlived; do
  for cfg in default rb720h rb1440h pct33; do
    sed -e "s/NAME/$prof-$cfg/g" -e "s/PROFILE/$prof/g" -e "s/EXTRA/${CFG[$cfg]}/" manifests/certificate.tmpl.yaml \
      | $K apply -f - >/dev/null
  done
done

# 7. Wait for every Certificate to be Ready, then record what cert-manager computed.
$K -n shop wait --for=condition=Ready certificate --all --timeout=${WAIT:-600s} >/dev/null
mkdir -p out
{ echo "cert-manager controller: $(grep -o 'version="[^"]*" git_commit="[^"]*"' "$WORK/controller.log" | head -1)"
  echo "pebble: $PEBBLE"; bin/kubectl version --client | head -1; $K version | grep Server
  bin/etcd --version | head -1; go version; } > out/versions.txt
$K -n shop get certificates -o json > "$WORK/certs.json"
python3 summarize.py "$WORK/certs.json" > out/summary.txt
# Sanity check from the Secret itself (openssl), for one cert per profile.
for prof in classic classic64 tlsserver shortlived; do
  echo "== $prof-rb720h (from the Secret, via openssl)"
  $K -n shop get secret "$prof-rb720h-tls" -o jsonpath='{.data.tls\.crt}' | base64 -d \
    | openssl x509 -noout -startdate -enddate
done > out/openssl-dates.txt
# What did cert-manager ask Pebble for? (requested duration on the CertificateRequest)
$K -n shop get certificaterequests -o custom-columns=NAME:.metadata.name,REQUESTED_DURATION:.spec.duration --sort-by=.metadata.name > out/requested-durations.txt
# Did cert-manager say anything when renewBefore (1440h) was longer than the 45d cert? Look at events and logs.
{ echo "== events for tlsserver-rb1440h"; $K -n shop get events --field-selector involvedObject.name=tlsserver-rb1440h \
    -o custom-columns=TYPE:.type,REASON:.reason,MESSAGE:.message
  echo "== controller log lines mentioning renewBefore: $(grep -ci 'renewbefore' "$WORK/controller.log" || true)"; } > out/silence-check.txt
cat out/summary.txt
