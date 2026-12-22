# Team WIP and Utilization Queue Demo

Companion repo for the article **A 95% Busy Team Turns a 4-Hour Ticket Into a 32.5-Day Lead Time**.

## What this is

A zero-dependency Python 3 discrete-event simulation (`queue_demo.py`) showing why pushing an engineering team from 75% to 95% utilization explodes lead time when task sizes vary, while a zero-variance factory at the same 95% load has zero wait.

## Setup and run

Requires Python 3.9+ (standard library only).

```bash
python3 queue_demo.py
```

## Highlighted results

100,000 tickets after 5,000 warmup, single shared lane, mean actual work = 4.0 hours (0.5 workday, 8h/day, 40h/week), `seed=42`:

```
=== variable software tasks (arrivals and work times vary) ===
 busy  ship/wk  avg WIP   p50 wait   avg wait   p95 wait   p95 lead
  50%      5.0      1.0       0.0h       4.1h      19.0h      3.1d
  75%      7.5      3.1       6.7h      12.6h      45.5h      6.3d
  90%      9.0      9.9      26.1h      39.9h     126.9h     16.4d
  95%      9.5     21.0      57.8h      84.3h     256.2h     32.5d

=== same 95% busy, zero variance (metronome factory: fixed arrivals, fixed 4.0h work) ===
 95%   ship/wk=9.5  avg WIP=1.0  p50 wait=0.0h  p95 wait=0.0h  p95 lead=0.5d

=== Little's Law check at 95% busy (variable) ===
avg WIP (L) = 21.00 tickets, throughput = 9.50/wk -> L/lambda = 88.4h vs measured mean lead = 88.4h
```

## Key takeaways

1. **Utilization hockey stick (Kingman's formula, 1961):** Going from 75% to 95% busy increases throughput by ~27% (7.5 -> 9.5/wk) while increasing mean wait by 6.7x (12.6h -> 84.3h) and p95 lead time by 5.2x (6.3d -> 32.5d).
2. **Variability is the multiplier:** At the exact same 95% busy with zero variance (fixed arrivals, fixed 4.0h work), wait time is `0.0h` and p95 lead time is `0.5d`.
3. **Little's Law (1961):** `L / lambda = 88.4h` matches the measured mean lead time of `88.4h`. Capping WIP is the direct lever on lead time.

## Caveats and model limits

- Single-server FIFO queue (M/M/1 for the variable run, D/D/1 for the factory run). Multi-server lanes (M/M/c) reduce wait slightly at the same utilization, but the hockey-stick explosion as `u -> 1` still holds.
- Context-switching penalty is omitted; adding it makes high WIP perform even worse than shown here.
- Exponential service times (task sizes that vary a lot) are a clean baseline; real software tasks often have heavier tails (lognormal/Pareto), which push p95 even higher.

## Sources

- J. F. C. Kingman (1961), "The single server queue in heavy traffic", *Math. Proc. Cambridge Phil. Soc.*, 57(4): 902.
- John D. C. Little (1961), "A Proof for the Queuing Formula: L = lambda * W", *Operations Research*, 9(3): 383-387.
- DORA, "Capabilities: Work in process limits": https://dora.dev/capabilities/wip-limits/
