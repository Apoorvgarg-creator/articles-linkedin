"""Toy checkout API that freezes for 1 second every 10 seconds (think GC pause or a stuck DB lock).
Fake service, localhost only."""
import time, threading
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler

START = time.monotonic()
FREEZE_EVERY_S = 10.0
FREEZE_FOR_S = 1.0
WORK_S = 0.002  # normal request: about 2 ms

class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        t = (time.monotonic() - START) % FREEZE_EVERY_S
        if t > FREEZE_EVERY_S - FREEZE_FOR_S:          # inside the freeze window
            time.sleep(FREEZE_EVERY_S - t)            # wait until it ends
        time.sleep(WORK_S)
        body = b'{"ok":true}'
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def log_message(self, *a):
        pass

if __name__ == "__main__":
    ThreadingHTTPServer.daemon_threads = True
    ThreadingHTTPServer(("127.0.0.1", 8099), Handler).serve_forever()
