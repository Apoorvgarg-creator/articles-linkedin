#!/usr/bin/env python3
"""Test real Istio automatic sidecar injection on a throwaway local Kubernetes API server."""
import base64, copy, json, os, pathlib, socket, subprocess, tempfile, time, sys
import yaml

HERE = pathlib.Path(__file__).resolve().parent
BIN = HERE / "bin"
ISTIO = "1.32.2"
work = pathlib.Path(tempfile.mkdtemp(prefix="istio-native-"))
procs = []
env = dict(os.environ)
env.pop("ENABLE_NATIVE_SIDECARS", None)

def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]

def run(args, data=None, extra=None, check=True):
    e = dict(env, **(extra or {}))
    r = subprocess.run([str(a) for a in args], input=data, text=True,
                       capture_output=True, env=e, timeout=90)
    if check and r.returncode:
        raise RuntimeError(f"Command failed: {args}\n{r.stderr}\n{r.stdout}")
    return r

def start(name, args):
    log = open(work / f"{name}.log", "w")
    p = subprocess.Popen([str(a) for a in args], stdout=log, stderr=subprocess.STDOUT, env=env)
    procs.append(p)
    return p

def k(*args, data=None, check=True):
    return run([BIN / "kubectl", *args], data=data, check=check)

def apply(obj):
    return k("apply", "-f", "-", data=yaml.safe_dump(obj, sort_keys=False))

def node(name, version):
    obj = {"apiVersion": "v1", "kind": "Node", "metadata": {"name": name},
           "status": {"nodeInfo": {"kubeletVersion": version}}}
    apply({key: val for key, val in obj.items() if key != "status"})
    k("patch", "node", name, "--subresource=status", "--type=merge",
      "-p", json.dumps({"status": obj["status"]}))
    actual = k("get", "node", name, "-o", "jsonpath={.status.nodeInfo.kubeletVersion}").stdout
    assert actual == version, (name, actual, version)

def set_nodes(versions):
    k("delete", "nodes", "--all", "--ignore-not-found")
    for i, v in enumerate(versions):
        node(f"node-{i+1}", v)

base = yaml.safe_load((HERE / "nightly-report.yaml").read_text())

def main():
    api, etcd, peer = free_port(), free_port(), free_port()
    # All credentials below are fake demo values for this throwaway localhost server.
    run(["openssl", "genrsa", "-out", work / "sa.key", "2048"])
    (work / "tokens.csv").write_text("fake-demo-token,demo-admin,demo-admin,system:masters\n")
    start("etcd", [BIN/"etcd", "--data-dir", work/"etcd",
                   "--listen-client-urls", f"http://127.0.0.1:{etcd}",
                   "--advertise-client-urls", f"http://127.0.0.1:{etcd}",
                   "--listen-peer-urls", f"http://127.0.0.1:{peer}"])
    time.sleep(1)
    start("apiserver", [BIN/"kube-apiserver", f"--etcd-servers=http://127.0.0.1:{etcd}",
          f"--secure-port={api}", "--bind-address=127.0.0.1", f"--cert-dir={work/'certs'}",
          f"--service-account-key-file={work/'sa.key'}",
          f"--service-account-signing-key-file={work/'sa.key'}",
          "--service-account-issuer=https://demo.invalid",
          f"--token-auth-file={work/'tokens.csv'}", "--authorization-mode=AlwaysAllow",
          "--service-cluster-ip-range=10.96.0.0/16"])
    kc = {"apiVersion":"v1","kind":"Config",
          "clusters":[{"name":"demo","cluster":{"server":f"https://127.0.0.1:{api}","insecure-skip-tls-verify":True}}],
          "users":[{"name":"demo","user":{"token":"fake-demo-token"}}],
          "contexts":[{"name":"demo","context":{"cluster":"demo","user":"demo"}}],
          "current-context":"demo"}
    (work/"kubeconfig").write_text(yaml.safe_dump(kc))
    # Always use the throwaway cluster, never the user's current cluster.
    env["KUBECONFIG"] = str(work/"kubeconfig")
    for _ in range(60):
        if k("get", "--raw", "/readyz", check=False).returncode == 0:
            break
        time.sleep(1)
    else:
        raise RuntimeError("API server did not become ready")

    k("create", "serviceaccount", "default", "-n", "default")
    print("istioctl:", run([BIN/"istioctl","version","--short"], check=False).stdout.strip())
    print(k("version","--client").stdout.splitlines()[0])
    print("Kubernetes server:", json.loads(k("version","-o","json").stdout)["serverVersion"]["gitVersion"])

    dist = BIN / f"istio-{ISTIO}"
    def generate(extra=()):
        text = run([BIN/"istioctl","manifest","generate","--manifests",dist/"manifests",*extra]).stdout
        return [d for d in yaml.load_all(text, Loader=getattr(yaml,"CSafeLoader",yaml.SafeLoader)) if d]

    docs = generate()
    for d in docs:
        if d.get("kind") == "ConfigMap":
            if d["metadata"]["name"] == "istio-sidecar-injector":
                (work/"inject.yaml").write_text(d["data"]["config"])
                (work/"values.yaml").write_text(d["data"]["values"])
            elif d["metadata"]["name"] == "istio":
                (work/"mesh.yaml").write_text(d["data"]["mesh"])

    import urllib.request

    batch = [d for d in docs if d.get("kind") in ("CustomResourceDefinition", "ConfigMap")]
    batch = [{"apiVersion":"v1","kind":"Namespace","metadata":{"name":"istio-system"}},
             {"apiVersion":"v1","kind":"Namespace","metadata":{"name":"reports","labels":{"istio-injection":"enabled"}}}] + batch
    # Server-side apply avoids annotation size limits on large CRDs.
    k("apply", "--server-side", "-f", "-", data=yaml.safe_dump_all(batch, sort_keys=False))
    k("wait","--for=condition=Established","crd","--all","--timeout=60s")
    k("create","serviceaccount","default","-n","reports")

    run(["openssl","req","-x509","-newkey","rsa:2048","-nodes","-days","1",
         "-subj","/CN=localhost","-addext","subjectAltName=DNS:localhost,IP:127.0.0.1",
         "-keyout",work/"tls.key","-out",work/"tls.crt"])

    (work/"ca.crt").write_bytes((work/"tls.crt").read_bytes())
    webhook = next(copy.deepcopy(d) for d in docs if d.get("kind") == "MutatingWebhookConfiguration")
    ports = {}
    while len(set(ports.values())) < 7:
        ports = {n: free_port() for n in ("http","https","grpc","secure","monitor","ctrlz","peer")}
    for w in webhook["webhooks"]:
        w["clientConfig"] = {
            "url": f"https://127.0.0.1:{ports['https']}{w['clientConfig']['service']['path']}",
            "caBundle": base64.b64encode((work/"tls.crt").read_bytes()).decode(),
        }

    istiod = None
    def launch(mode):
        nonlocal istiod
        if istiod is not None:
            istiod.terminate()
            try:
                istiod.wait(timeout=8)
            except subprocess.TimeoutExpired:
                istiod.kill()
                istiod.wait()
        e = dict(env, POD_NAMESPACE="istio-system")
        # Default case leaves the environment variable unset, as the default install does.
        e.pop("ENABLE_NATIVE_SIDECARS", None)
        if mode != "auto":
            e["ENABLE_NATIVE_SIDECARS"] = mode
        log = open(work/"istiod.log","a")
        args = [BIN/"pilot-discovery","discovery",f"--kubeconfig={work/'kubeconfig'}",
                f"--meshConfig={work/'mesh.yaml'}",f"--namespace=istio-system",
                f"--httpAddr=127.0.0.1:{ports['http']}",f"--httpsAddr=127.0.0.1:{ports['https']}",
                f"--grpcAddr=127.0.0.1:{ports['grpc']}",f"--secureGRPCAddr=127.0.0.1:{ports['secure']}",
                f"--monitoringAddr=127.0.0.1:{ports['monitor']}",f"--ctrlz_port={ports['ctrlz']}",
                f"--tlsCertFile={work/'tls.crt'}",f"--tlsKeyFile={work/'tls.key'}",f"--caCertFile={work/'ca.crt'}",
                "--shutdownDuration=0s"]
        istiod = subprocess.Popen([str(a) for a in args],stdout=log,stderr=subprocess.STDOUT,env=e,cwd=work)
        procs.append(istiod)
        for _ in range(120):
            if istiod.poll() is not None:
                raise RuntimeError("istiod exited")
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{ports['http']}/ready",timeout=1) as r:
                    if r.status == 200:
                        return
            except Exception:
                pass
            time.sleep(.5)
        raise RuntimeError("istiod did not become ready")

    def make_pod(name, annotations=None):
        template = copy.deepcopy(base["spec"]["template"])
        template["metadata"]["name"] = "nightly-" + name
        template["metadata"]["namespace"] = "reports"
        if annotations:
            template["metadata"]["annotations"] = annotations
        template.update(apiVersion="v1",kind="Pod")
        return template

    def classify(spec):
        found=[]
        for field in ("initContainers","containers"):
            for c in spec.get(field,[]):
                if c["name"] == "istio-proxy":
                    found.append((field,c))
        assert len(found)==1, found
        field,proxy=found[0]
        native=field=="initContainers" and proxy.get("restartPolicy")=="Always"
        return native,proxy

    def report(name, spec):
        native, proxy=classify(spec)
        out=HERE/"generated"
        out.mkdir(exist_ok=True)
        (out/f"{name}.yaml").write_text(yaml.safe_dump(spec,sort_keys=False))
        hooks=proxy.get("lifecycle",{})
        print(f"{name:22} {'native' if native else 'legacy':6} "
              f"init={','.join(c['name'] for c in spec.get('initContainers',[]))} "
              f"main={','.join(c['name'] for c in spec['containers'])} "
              f"hooks={','.join(hooks) or 'none'}",flush=True)
        return native,proxy

    cases = [
        ("modern", ["v1.37.3","v1.37.3"], {}, "auto", True),
        ("minimum", ["v1.33.0"], {}, "auto", True),
        ("mixed", ["v1.37.3","v1.32.0"], {}, "auto", False),
        ("mixed-hold", ["v1.37.3","v1.32.0"], {"proxy.istio.io/config": '{"holdApplicationUntilProxyStarts": true}'}, "auto", False),
        ("mixed-job-native", ["v1.37.3","v1.32.0"], {"sidecar.istio.io/nativeSidecar":"true"}, "auto", True),
        ("modern-opt-out", ["v1.37.3","v1.37.3"], {"sidecar.istio.io/nativeSidecar":"false"}, "auto", False),
        ("compatibility-off", ["v1.37.3"], {}, "false", False),
        ("upgraded", ["v1.37.3","v1.37.3"], {}, "auto", True),
    ]
    results={}
    registered=False
    for name,versions,ann,mode,expected in cases:
        set_nodes(versions)
        launch(mode)
        if not registered:
            apply(webhook)
            registered=True
        pod=make_pod(name,ann)
        # Persist one Pod per case so the result is the object stored by the API server.
        created=None
        last=None
        for attempt in range(20):
            r=k("create","-f","-","-o","json",data=json.dumps(pod),check=False)
            if r.returncode==0:
                created=json.loads(r.stdout)
                break
            last=r.stderr
            time.sleep(.5)
        if created is None:
            raise RuntimeError(last)
        native,proxy=report(name,created["spec"])
        results[name]=native
        assert native==expected, f"{name}: expected native={expected}, got {native}"

    # Manual injection with saved local configuration, on the same modern nodes.
    manual=run([BIN/"istioctl","kube-inject","-f",HERE/"nightly-report.yaml",
                "--injectConfigFile",work/"inject.yaml","--valuesFile",work/"values.yaml",
                "--meshConfigFile",work/"mesh.yaml"])
    manual_obj=next(d for d in yaml.safe_load_all(manual.stdout) if d)
    manual_native,_=report("manual-local",manual_obj["spec"]["template"]["spec"])
    assert not manual_native

    # Verify that changing configuration does not alter an already stored Pod.
    before=json.loads(k("get","pod","nightly-mixed","-n","reports","-o","json").stdout)
    existing,_=classify(before["spec"])
    assert not existing
    print("existing Pod from mixed case after node upgrade: legacy")

    compat=generate(["--set","values.compatibilityVersion=1.26"])
    def flags(manifest):
        return [e.get("value") for d in manifest
                if d.get("kind")=="Deployment" and d["metadata"]["name"]=="istiod"
                for c in d["spec"]["template"]["spec"]["containers"]
                for e in c.get("env",[]) if e.get("name")=="ENABLE_NATIVE_SIDECARS"]
    default_flags=flags(docs)
    compat_flags=flags(compat)
    print("default install ENABLE_NATIVE_SIDECARS:",default_flags or "not set (code default applies)")
    print("compatibilityVersion=1.26 ENABLE_NATIVE_SIDECARS:",compat_flags)
    assert compat_flags==["false"],compat_flags
    print(f"{sum(results.values())} of {len(results)} automatic cases injected a native sidecar.")
    print("istio-proxy resources:",json.dumps(proxy["resources"],sort_keys=True))
    print("All assertions passed.")

try:
    main()
except BaseException:
    for name in ("istiod", "apiserver", "etcd"):
        log = work / f"{name}.log"
        if log.exists():
            print(f"--- {name} log tail ---", file=sys.stderr)
            print("\n".join(log.read_text(errors="replace").splitlines()[-15:]), file=sys.stderr)
    raise
finally:
    import shutil
    for p in procs:
        p.terminate()
    for p in procs:
        try:
            p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
    shutil.rmtree(work, ignore_errors=True)
