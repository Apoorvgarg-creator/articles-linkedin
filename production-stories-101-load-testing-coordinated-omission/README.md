# Coordinated omission: a 30-second demo

A toy checkout API that answers in about 2 ms but freezes for 1 second every 10 seconds.
Two load generators aim at the same 100 requests/second for 30 seconds (3000 planned requests).

## Key result (real output, two runs, Python 3, localhost)

```
closed  sent= 2702/3000  p50=3.0ms  p90=3.3ms  p99=4.1ms  max=1002.6ms
open    sent= 3000/3000  p50=3.3ms  p90=8.0ms  p99=904.3ms  max=1002.0ms
closed  sent= 2703/3000  p50=3.0ms  p90=3.3ms  p99=3.9ms  max=1002.2ms
open    sent= 3000/3000  p50=3.6ms  p90=21.2ms  p99=910.2ms  max=1012.5ms
```

- **closed** (wrong for public traffic): send, wait for reply, send next. Timer starts at the real send. Skips about 300 requests during freezes, so p99 looks like 4 ms.
- **open**: requests start on a fixed schedule. Timer starts at the planned start time. p99 is about 900 ms.

p90 for the open run varies between runs (8 to 21 ms) because it sits right at the edge of the 10% of time the server is frozen.

## Pictures (diagrams/)

- `polite-tester-waits.png`: the tester that waits for each slow reply.
- `toy-api-freezes.png`: the 30-second timeline with the three 1-second freezes (9-10, 19-20, 29-30 s).
- `planned-vs-sent-dots.png`: 3000 planned requests (1 dot = 10), 2702 sent, gaps at the freezes.
- `closed-vs-open-p99.png`: p99 4.1 ms (closed) vs 904.3 ms (open), drawn to scale.

## Files

- `demo/server.py`: the toy checkout API (about 2 ms per request, frozen for 1 s of every 10 s).
- `demo/load.py`: the two load generators, `closed` and `open`.
- `demo/run-output.txt`: saved output of two real runs.
- `article.md`: the full article. `SOURCES.md`: where each claim comes from.

## Run it

```
cd demo
python3 server.py &
python3 load.py closed
python3 load.py open
kill %1
```

Each run takes about 30 seconds. The numbers will differ a little on your machine. Compare the `sent=` count and the p99 between the two runs.

No dependencies beyond the Python standard library.

## In real tools

- k6: `constant-arrival-rate` / `ramping-arrival-rate` executors are the open model. `constant-vus` / `ramping-vus` are closed.
- wrk2: `-R <rate>` gives constant throughput and times requests from their planned send time.

## Limits

One machine, Python threads, a perfectly regular fake freeze. The client has its own overhead (open p50 is slightly higher). The pattern matters, not the exact milliseconds. Not a benchmark of any real tool.
