"""Same target rate (100 requests/second for 30 s), two ways of measuring.
closed: send, wait for the reply, then send the next one. Latency timed from the real send.
open:   requests start on a fixed schedule, whether or not old ones finished.
        Latency timed from when the request was SUPPOSED to start."""
import sys, time, threading, http.client
from concurrent.futures import ThreadPoolExecutor

RATE = 100
DURATION_S = 30
INTERVAL = 1.0 / RATE
PLANNED = RATE * DURATION_S

def hit():
    c = http.client.HTTPConnection("127.0.0.1", 8099, timeout=10)
    c.request("POST", "/checkout", body=b"{}")
    c.getresponse().read()
    c.close()

def pct(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(round(p / 100 * len(xs))) - 1)]

def report(name, lat):
    ms = [x * 1000 for x in lat]
    print(f"{name:7} sent={len(ms):5}/{PLANNED}  p50={pct(ms,50):7.1f}ms  p90={pct(ms,90):7.1f}ms  "
          f"p99={pct(ms,99):7.1f}ms  max={max(ms):7.1f}ms")

def closed():
    lat, start = [], time.monotonic()
    next_at = start
    while time.monotonic() - start < DURATION_S:
        now = time.monotonic()
        if now < next_at:
            time.sleep(next_at - now)
        t0 = time.monotonic()
        hit()
        lat.append(time.monotonic() - t0)
        next_at = max(next_at + INTERVAL, time.monotonic())  # behind? skip ahead, like most tools
    report("closed", lat)

def open_model():
    lat, lock = [], threading.Lock()
    start = time.monotonic() + 0.2
    def job(planned):
        hit()
        with lock:
            lat.append(time.monotonic() - planned)
    with ThreadPoolExecutor(max_workers=300) as pool:
        for i in range(PLANNED):
            planned = start + i * INTERVAL
            now = time.monotonic()
            if now < planned:
                time.sleep(planned - now)
            pool.submit(job, planned)
    report("open", lat)

if __name__ == "__main__":
    {"closed": closed, "open": open_model}[sys.argv[1]]()
