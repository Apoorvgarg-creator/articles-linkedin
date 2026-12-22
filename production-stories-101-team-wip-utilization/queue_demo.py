#!/usr/bin/env python3
"""
Queueing and utilization demo for a small engineering team's ticket lane.

Simulates 100,000 tickets arriving at a single lane (e.g., code review + deploy
or a small team's shared backlog) where each ticket takes an average of 4.0
hours of actual work (0.5 workdays, 8-hour workday).

Compares:
1. Utilization sweep (50%, 75%, 90%, 95%) with realistic variable task sizes
   (arrivals and service times vary, exponential).
2. The same 95% utilization on a metronome factory (constant arrivals and
   constant 4.0h tasks) to isolate variability.
3. Little's Law verification (L = lambda * W) from the simulation itself.
"""

import math
import random
import statistics

MEAN_WORK_HOURS = 4.0
WORKDAY_HOURS = 8.0
N_TICKETS = 100_000
WARMUP = 5_000
SEED = 42


def percentile(sorted_vals: list[float], p: float) -> float:
    idx = min(len(sorted_vals) - 1, int(math.ceil(p * len(sorted_vals))) - 1)
    return sorted_vals[max(0, idx)]


def simulate_lane(utilization: float, variable: bool = True, seed: int = SEED) -> dict:
    rng = random.Random(seed)
    arrival_rate = utilization / MEAN_WORK_HOURS  # tickets per hour
    mean_interarrival = 1.0 / arrival_rate

    t_arrive = 0.0
    t_free = 0.0

    waits = []
    leads = []
    area_in_system = 0.0
    measure_start = 0.0
    measure_end = 0.0

    # Track time-averaged WIP via event integral on measured window
    events = []

    for i in range(N_TICKETS + WARMUP):
        inter = rng.expovariate(arrival_rate) if variable else mean_interarrival
        service = rng.expovariate(1.0 / MEAN_WORK_HOURS) if variable else MEAN_WORK_HOURS
        t_arrive += inter
        t_start = max(t_arrive, t_free)
        t_done = t_start + service
        t_free = t_done

        if i == WARMUP:
            measure_start = t_arrive
        if i >= WARMUP:
            waits.append(t_start - t_arrive)
            leads.append(t_done - t_arrive)
            events.append((t_arrive, +1))
            events.append((t_done, -1))
            measure_end = t_done

    # Compute exact time-averaged WIP over [measure_start, measure_end]
    events.sort()
    wip = 0
    prev_t = measure_start
    for t, delta in events:
        if t > prev_t:
            area_in_system += wip * (t - prev_t)
            prev_t = t
        wip += delta
    total_time = measure_end - measure_start
    avg_wip = area_in_system / total_time
    measured_rate = N_TICKETS / total_time  # tickets per hour

    waits_sorted = sorted(waits)
    leads_sorted = sorted(leads)
    mean_wait = statistics.fmean(waits)
    mean_lead = statistics.fmean(leads)

    return {
        "u": utilization,
        "mean_wait_h": mean_wait,
        "p50_wait_h": percentile(waits_sorted, 0.50),
        "p95_wait_h": percentile(waits_sorted, 0.95),
        "mean_lead_h": mean_lead,
        "p95_lead_h": percentile(leads_sorted, 0.95),
        "avg_wip": avg_wip,
        "throughput_per_week": measured_rate * 40.0,
        "littles_w_h": avg_wip / measured_rate,
        "kingman_wait_h": (utilization / (1.0 - utilization)) * MEAN_WORK_HOURS if variable else 0.0,
    }


def main() -> None:
    print(f"Ticket lane: mean work = {MEAN_WORK_HOURS:.1f}h (0.5 workday), n = {N_TICKETS:,} tickets (seed={SEED})")
    print()
    print("=== variable software tasks (arrivals and work times vary) ===")
    print(
        f"{'busy':>5}  {'ship/wk':>7}  {'avg WIP':>7}  "
        f"{'p50 wait':>9}  {'avg wait':>9}  {'p95 wait':>9}  {'p95 lead':>9}"
    )
    for u in (0.50, 0.75, 0.90, 0.95):
        r = simulate_lane(u, variable=True)
        print(
            f"{int(u * 100):>4}%  "
            f"{r['throughput_per_week']:>7.1f}  "
            f"{r['avg_wip']:>7.1f}  "
            f"{r['p50_wait_h']:>8.1f}h  "
            f"{r['mean_wait_h']:>8.1f}h  "
            f"{r['p95_wait_h']:>8.1f}h  "
            f"{r['p95_lead_h'] / WORKDAY_HOURS:>7.1f}d"
        )

    print()
    print("=== same 95% busy, zero variance (metronome factory: fixed arrivals, fixed 4.0h work) ===")
    f = simulate_lane(0.95, variable=False)
    print(
        f" 95%   ship/wk={f['throughput_per_week']:.1f}  avg WIP={f['avg_wip']:.1f}  "
        f"p50 wait={f['p50_wait_h']:.1f}h  p95 wait={f['p95_wait_h']:.1f}h  "
        f"p95 lead={f['p95_lead_h'] / WORKDAY_HOURS:.1f}d"
    )

    print()
    print("=== Little's Law check at 95% busy (variable) ===")
    r95 = simulate_lane(0.95, variable=True)
    print(
        f"avg WIP (L) = {r95['avg_wip']:.2f} tickets, "
        f"throughput = {r95['throughput_per_week']:.2f}/wk -> "
        f"L/lambda = {r95['littles_w_h']:.1f}h vs measured mean lead = {r95['mean_lead_h']:.1f}h"
    )


if __name__ == "__main__":
    main()
