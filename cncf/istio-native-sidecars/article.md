# Istio Jobs Can Stay Unfinished After the Work Is Done

The nightly report is done, but its Kubernetes Job is still running. With an old-style Istio sidecar, the helper keeps going after the app stops. A native sidecar starts before the app and stops after it.

![Istio nightly report, diagram 1](article-images/img-01.png)

## One report, one phone helper

Think about a child who must send a school report by phone. A helper carries the message.

The child should start after the helper arrives. The helper should leave after the child sends the report.

Kubernetes, a system that runs programs on your machines, puts your code in a Pod: a small group of programs that live together. A Job runs a Pod until its work is done. My test Job is `nightly-report`, and its app is `report`.

Istio adds a helper called a proxy to carry messages between programs. That saves a small team from building traffic rules and monitoring into every app. The proxy sits beside the app as a sidecar, named `istio-proxy`.

It costs resources. Each proxy in my demo reserved 0.1 CPU and 128Mi of memory.

![Istio nightly report, diagram 2](article-images/img-02.png)

## Why the old helper stays

An old-style proxy is a regular program in the Pod. If the app starts first, its first message can fail. If the app finishes first, the proxy can keep the Job running.

Istio 1.32.2 chooses native sidecars by default on supported machines. Still, I got the old kind from the same release. An Istio 1.26 compatibility setting turns native sidecars off. So does the Pod annotation `sidecar.istio.io/nativeSidecar: "false"`. An annotation is a note attached to a Pod.

## The wrong fix: wait at the start

This fix is wrong for a Job that will not end:

```yaml
proxy.istio.io/config: '{"holdApplicationUntilProxyStarts": true}'
```

The helper arrives before the app starts. Nobody tells the helper to leave.

Trimmed output from the demo:

```
mixed-hold    legacy init=check-report-store,istio-init main=istio-proxy,report hooks=postStart
```

The `postStart` hook makes the report wait until the proxy is ready. The proxy is still in the main programs list. The earlier `check-report-store` step also runs before the proxy.

![Istio nightly report, diagram 3](article-images/img-03.png)

A Job time limit only ends the problem badly: Kubernetes marks the Job as failed.

## Make Kubernetes manage the helper

Remove the old compatibility setting or opt-out note, and Istio can choose a native sidecar. To request one for this Job on Kubernetes 1.33 or later, use:

```yaml
sidecar.istio.io/nativeSidecar: "true"
```

Put that note under `spec.template.metadata.annotations`. Trimmed demo output with the default settings:

```
modern        native init=istio-init,istio-proxy,check-report-store main=report hooks=preStop
```

The proxy starts before the storage check and stays while the report runs. Then Kubernetes stops the proxy after the report ends. The helper arrives first and leaves last.

![Istio nightly report, diagram 4](article-images/img-04.png)

## What the demo showed

I ran real Istio 1.32.2 with a local Kubernetes 1.37.3 API server, the service that stores Pod settings. It created 8 Pods from the same Job under different settings. 4 got native sidecars. 4 got old-style ones. Three runs gave the same output.

![Istio nightly report, diagram 5](article-images/img-05.png)

Istio adds the proxy only when a Pod is created. An old Pod stayed old-style after I fixed the setup. Create a new run of the Job.

## Limits / when to skip it

- I checked stored Pods. I did not run containers or measure cost or speed. The shutdown behavior comes from Kubernetes and Istio docs.
- Both kinds reserved the same resources. Native sidecars change when the helper starts and stops.
- Test first if other tools change your proxy. Istio warns that those tools may expect the old layout.
- If the Job needs no Istio features, turn off injection and skip the helper.

Check your next report Pod:

```bash
kubectl get pod POD -n reports -o custom-columns='NAME:.metadata.name,INIT:.spec.initContainers[*].name,MAIN:.spec.containers[*].name'
```

Is `istio-proxy` in `spec.initContainers` or `spec.containers`?
