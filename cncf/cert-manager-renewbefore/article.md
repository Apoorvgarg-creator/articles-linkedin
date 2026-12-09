# A 60-Day renewBefore Renews a 64-Day Cert on Day 4

cert-manager set my renewal to day 4.

I gave cert-manager v1.21.3 a Certificate with `renewBefore: 1440h` (60 days). A local ACME server handed back a 64-day cert, the lifetime Let's Encrypt moves to on February 10, 2027. cert-manager scheduled the renewal for day 4.00. On a 45-day cert, the same line was ignored without a word.

The fix is one line: use `renewBeforePercentage`, or delete `renewBefore`.

![Same note. Three renew days.](article-images/img-01.png)

## Who picks the lifetime?

Think of a library book. You leave a note: "remind me 60 days before it is due."

The library picks the loan length, not you. With ACME (the protocol Let's Encrypt speaks), the CA (the company that signs certs) picks the lifetime. cert-manager does not even send one to Let's Encrypt.

Let's Encrypt is shortening its loans:

- Today: 90 days (default)
- Feb 10, 2027: 64 days
- Feb 16, 2028: 45 days
- Already: 45 days with the opt-in `tlsserver` profile

You see the new length at your next renewal after each date.

![The CA picks the lifetime](article-images/img-02.png)

## The wrong way

This config is wrong on purpose. It was written for 90-day certs:

```yaml
spec:
  secretName: shop-tls
  issuerRef:
    name: letsencrypt
  renewBefore: 1440h   # 60 days, hardcoded
```

Same Certificate, four lifetimes. Real `status.renewalTime` from the demo:

```
lifetime  renews at  % of life
 90.00d     30.00d      33.3%
 64.00d      4.00d       6.2%
 45.00d     30.00d      66.7%
  6.67d      4.44d      66.7%
```

(trimmed) Shorter is not always earlier. 64 days renews on day 4. 45 days renews on day 30.

## The rule, in cert-manager's code

`renewaltime.go` measures the cert it actually got: `notAfter - notBefore`. Then it picks one of three doors (comments trimmed):

```go
if renewBefore != nil && renewBefore.Duration > 0 && renewBefore.Duration < actualDuration {
    return renewBefore.Duration
} else if renewBeforePercentage != nil && *renewBeforePercentage > 0 && *renewBeforePercentage < 100 {
    return time.Duration(float64(actualDuration) * float64(*renewBeforePercentage) / 100)
}
return actualDuration / 3
```

Door 1: your `renewBefore`, but only if it is shorter than the real lifetime.
Door 2: your percentage.
Door 3: renew at 2/3 of the life.

60 days fits inside 64. So door 1 wins, and 64 - 60 = day 4.
60 days does not fit inside 45. So cert-manager skips it and uses door 3.

Back to the library: if the loan is shorter than 60 days, your note goes in the bin and the library uses its own rule.

![Three doors, tried in order](article-images/img-03.png)

## Why nobody notices

No error. No warning event. At log level 2, zero controller log lines mention `renewBefore`. The check at apply time compares `renewBefore` with `spec.duration`, which defaults to 90 days. It never sees the real 64-day cert.

The docs recommend `renewBeforePercentage` "to prevent renewal loops in case the actual duration is less than expected." They do not say that a too-long `renewBefore` is dropped.

So the cert never expires and no alert fires. You pay quietly. Renewing on day 4 means about 16 renewals per 64 days instead of 1 or 2. Each one is a new order, a new key by default, a Secret update and maybe a pod reload. And Let's Encrypt is cutting how long it reuses a domain check (10 days in 2027, 7 hours in 2028), so more renewals will need a fresh challenge.

![Skipped. Not a word said.](article-images/img-04.png)

## The fix

```yaml
spec:
  renewBeforePercentage: 33   # renew with 33% of the life left
```

Demo output:

```
lifetime  renews at  % of life
 90.00d     60.30d      67.0%
 64.00d     42.88d      67.0%
 45.00d     30.15d      67.0%
  6.67d      4.47d      67.0%
```

(trimmed) Or delete `renewBefore` and get 2/3 for free. That is also what Let's Encrypt suggests: renew at about 2/3 of the lifetime.

![A percent scales with the cert](article-images/img-05.png)

Longer term, ARI (the CA tells your client when to renew) is in cert-manager v1.21 behind the alpha `ACMEUseARI` gate, off by default.

## Limits

Measured with the cert-manager v1.21.3 controller, a local ACME server (Pebble v2.10.3) copying Let's Encrypt lifetimes, and kube-apiserver v1.37.3 on localhost. No webhook, no real Let's Encrypt, and I did not wait 4 days for a real renewal. A small Go program calling cert-manager's own function prints the same numbers.

When to skip it: if you never set `renewBefore`, you already renew at 2/3.

Run `kubectl get certificates -A -o yaml | grep renewBefore:` today. What number do you find?

Code, full config and real output: [README.md](README.md) and [example/](example/).
