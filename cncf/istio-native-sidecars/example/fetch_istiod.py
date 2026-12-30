#!/usr/bin/env python3
"""Extract the official istiod binary from Istio's public container image, without Docker."""
import hashlib, io, json, pathlib, subprocess, tarfile, urllib.request

VERSION = "1.32.2"
REPO = "istio/pilot"
BIN = pathlib.Path(__file__).resolve().parent / "bin"
ACCEPT = ", ".join([
    "application/vnd.docker.distribution.manifest.list.v2+json",
    "application/vnd.oci.image.index.v1+json",
    "application/vnd.docker.distribution.manifest.v2+json",
    "application/vnd.oci.image.manifest.v1+json",
])

def main():
    with urllib.request.urlopen(
        f"https://auth.docker.io/token?service=registry.docker.io&scope=repository:{REPO}:pull",
        timeout=60) as r:
        token = json.load(r)["token"]

    def get(path, digest=None):
        # curl drops the Authorization header when a download redirects to another host.
        data = subprocess.run(
            ["curl", "-fsSL", "--retry", "3", "-H", "Authorization: Bearer " + token,
             "-H", "Accept: " + ACCEPT, f"https://registry-1.docker.io/v2/{REPO}/{path}"],
            check=True, capture_output=True).stdout
        if digest and "sha256:" + hashlib.sha256(data).hexdigest() != digest:
            raise RuntimeError("Image digest mismatch: " + path)
        return data

    index = json.loads(get(f"manifests/{VERSION}"))
    digest = next(m["digest"] for m in index["manifests"]
                  if m["platform"] == {"architecture": "amd64", "os": "linux"})
    manifest = json.loads(get(f"manifests/{digest}", digest))
    found = False
    BIN.mkdir(exist_ok=True)
    for layer in manifest["layers"]:
        data = get("blobs/" + layer["digest"], layer["digest"])
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:*") as tar:
            for m in tar:
                if m.isfile() and m.name.lstrip("./") == "usr/local/bin/pilot-discovery":
                    (BIN / "pilot-discovery").write_bytes(tar.extractfile(m).read())
                    (BIN / "pilot-discovery").chmod(0o755)
                    found = True
    if not found:
        raise RuntimeError("pilot-discovery not found in image")
    print("istiod image:", f"docker.io/{REPO}@{digest}")

if __name__ == "__main__":
    main()
