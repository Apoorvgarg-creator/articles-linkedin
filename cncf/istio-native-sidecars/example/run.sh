#!/usr/bin/env bash
# Needs: Linux amd64, bash, curl, tar, openssl, Python 3 with PyYAML.
set -euo pipefail
cd "$(dirname "$0")"
ISTIO=1.32.2
K8S=v1.37.3
ETCD=v3.7.4
mkdir -p bin

if [ ! -x bin/istioctl ] || [ ! -d "bin/istio-$ISTIO/manifests" ]; then
  url="https://github.com/istio/istio/releases/download/$ISTIO/istio-$ISTIO-linux-amd64.tar.gz"
  curl -fsSL "$url" -o bin/istio.tar.gz
  want=$(curl -fsSL "$url.sha256" | cut -d' ' -f1)
  echo "$want  bin/istio.tar.gz" | sha256sum -c -
  tar -xzf bin/istio.tar.gz -C bin
  cp "bin/istio-$ISTIO/bin/istioctl" bin/istioctl
  rm bin/istio.tar.gz
fi
for b in kube-apiserver kubectl; do
  if [ ! -x "bin/$b" ]; then
    curl -fsSL "https://dl.k8s.io/release/$K8S/bin/linux/amd64/$b" -o "bin/$b"
    want=$(curl -fsSL "https://dl.k8s.io/release/$K8S/bin/linux/amd64/$b.sha256")
    echo "$want  bin/$b" | sha256sum -c -
    chmod +x "bin/$b"
  fi
done
if [ ! -x bin/etcd ]; then
  curl -fsSL "https://github.com/etcd-io/etcd/releases/download/$ETCD/etcd-$ETCD-linux-amd64.tar.gz" -o bin/etcd.tar.gz
  want=$(curl -fsSL "https://github.com/etcd-io/etcd/releases/download/$ETCD/SHA256SUMS" | grep "etcd-$ETCD-linux-amd64.tar.gz$" | cut -d' ' -f1)
  echo "$want  bin/etcd.tar.gz" | sha256sum -c -
  tar -xzf bin/etcd.tar.gz -C bin --strip-components=1 "etcd-$ETCD-linux-amd64/etcd"
  rm bin/etcd.tar.gz
fi
if [ ! -x bin/pilot-discovery ]; then
  python3 fetch_istiod.py
fi
python3 demo.py "$@"
