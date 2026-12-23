import json
import logging
import os
import signal
import threading
import time
import urllib.request
import uuid
from http.client import HTTPException
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlencode, urlsplit


LOG = logging.getLogger("logbroker")
CREATE_TABLE = """CREATE TABLE IF NOT EXISTS default.kek (
    a Int32, b String
) ENGINE = MergeTree ORDER BY a"""
MAX_REQUEST_BYTES = 1024 * 1024


def sync_directory(path):
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


class DiskBuffer:
    def __init__(self, path):
        self.path = Path(path)
        self.path.mkdir(parents=True, exist_ok=True)
        sync_directory(self.path.parent)
        self.ready = self.path / "ready"
        self.pending = self.path / "pending"
        self.lock = threading.Lock()

    def append(self, rows):
        data = "".join(json.dumps(row, ensure_ascii=True) + "\n" for row in rows)
        with self.lock:
            if not self.ready.exists():
                self.ready.mkdir()
                sync_directory(self.path)
            name = f"{time.time_ns():020d}-{uuid.uuid4().hex}"
            temporary = self.ready / f"{name}.tmp"
            with temporary.open("x", encoding="utf-8") as file:
                file.write(data)
                file.flush()
                os.fsync(file.fileno())
            temporary.rename(self.ready / f"{name}.jsonl")
            sync_directory(self.ready)

    def claim(self):
        with self.lock:
            while True:
                if self.pending.exists():
                    files = sorted(self.pending.glob("*.jsonl"))
                    if files:
                        return files
                    # A crash can leave an acknowledged directory or just a temporary file.
                    self._remove_pending()
                if not any(self.ready.glob("*.jsonl")):
                    return []
                self.ready.rename(self.pending)
                sync_directory(self.path)

    def acknowledge(self):
        with self.lock:
            self._remove_pending()

    def _remove_pending(self):
        for file in self.pending.iterdir():
            file.unlink()
        self.pending.rmdir()
        sync_directory(self.path)


class ClickHouse:
    def __init__(self, url, user, password):
        self.url = url.rstrip("/")
        self.headers = {"X-ClickHouse-User": user, "X-ClickHouse-Key": password}
        self.table_ready = False
        self.http = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def query(self, sql, body=b""):
        params = urlencode({"query": sql, "wait_end_of_query": "1"})
        request = urllib.request.Request(f"{self.url}/?{params}", data=body, headers=self.headers)
        with self.http.open(request, timeout=5) as response:
            return response.read()

    def insert(self, payload):
        if not self.table_ready:
            self.query(CREATE_TABLE)
            self.table_ready = True
        response = self.query("INSERT INTO default.kek FORMAT JSONEachRow", payload)
        if response.strip():
            raise RuntimeError("ClickHouse returned an unexpected INSERT response")

    def show_create_table(self):
        self.query(CREATE_TABLE)
        return self.query("SHOW CREATE TABLE default.kek FORMAT TabSeparatedRaw").decode("utf-8")


class BatchWorker:
    def __init__(self, buffer, database):
        self.buffer = buffer
        self.database = database
        self.last_attempt = -float("inf")
        self.stop = threading.Event()
        self.thread = threading.Thread(target=self.run, name="clickhouse-writer")

    def flush_once(self):
        try:
            files = self.buffer.claim()
            if not files:
                return "empty"
            payload = b"".join(file.read_bytes() for file in files)
            time.sleep(max(0, self.last_attempt + 1 - time.monotonic()))
            self.last_attempt = time.monotonic()
            self.database.insert(payload)
            self.buffer.acknowledge()
            LOG.info("ClickHouse batch inserted rows=%d requests=%d", payload.count(b"\n"), len(files))
            return "sent"
        except (OSError, HTTPException, RuntimeError) as error:
            LOG.warning("Batch remains on disk: %s", error)
            return "retry"

    def run(self):
        while not self.stop.is_set():
            self.flush_once()
            self.stop.wait(1)

    def close(self):
        self.stop.set()
        self.thread.join()
        while self.flush_once() == "sent":
            pass


def parse_rows(body):
    data = json.loads(body)
    rows = data if isinstance(data, list) else [data]
    if not rows:
        raise ValueError("Provide at least one row")
    for row in rows:
        if (
            not isinstance(row, dict)
            or row.keys() != {"a", "b"}
            or type(row["a"]) is not int
            or not -(2**31) <= row["a"] < 2**31
            or not isinstance(row["b"], str)
        ):
            raise ValueError("Each row must have a (Int32) and b (String)")
    return rows


class LogbrokerHandler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(10)
        super().setup()

    def respond(self, status, value):
        body = json.dumps(value).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/healthcheck":
            self.respond(200, {"status": "ok", "backend": self.server.backend})
        elif path == "/show_create_table":
            try:
                ddl = self.server.database.show_create_table()
            except (OSError, HTTPException):
                self.respond(503, {"error": "ClickHouse unavailable"})
            else:
                self.respond(200, {"create_table": ddl})
        else:
            self.respond(404, {"error": "not found"})

    def do_POST(self):
        if urlsplit(self.path).path != "/write_log":
            self.respond(404, {"error": "not found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= MAX_REQUEST_BYTES:
                self.respond(413, {"error": "body size must be between 1 byte and 1 MiB"})
                return
            rows = parse_rows(self.rfile.read(length))
        except (ValueError, UnicodeError):
            self.respond(400, {"error": "expected JSON object or array of {a: Int32, b: String}"})
            return
        except OSError:
            self.respond(408, {"error": "request body timeout"})
            return
        try:
            self.server.buffer.append(rows)
        except OSError:
            LOG.exception("Could not write request to disk")
            self.respond(503, {"error": "buffer unavailable"})
            return
        self.respond(200, {"accepted": len(rows), "backend": self.server.backend})
        LOG.info("Accepted rows=%d backend=%s", len(rows), self.server.backend)

    def log_message(self, fmt, *args):
        LOG.info("%s %s", self.client_address[0], fmt % args)


class LogbrokerServer(ThreadingHTTPServer):
    daemon_threads = False


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    buffer = DiskBuffer(os.getenv("LOGBROKER_BUFFER_DIR", "./buffer"))
    database = ClickHouse(
        os.getenv("CLICKHOUSE_URL", "http://127.0.0.1:8123"),
        os.getenv("CLICKHOUSE_USER", "default"),
        os.getenv("CLICKHOUSE_PASSWORD", ""),
    )
    address = os.getenv("LOGBROKER_BIND", "127.0.0.1")
    port = int(os.getenv("LOGBROKER_PORT", "8080"))
    shutdown = threading.Event()

    def request_shutdown(_signum, _frame):
        shutdown.set()

    signal.signal(signal.SIGTERM, request_shutdown)
    signal.signal(signal.SIGINT, request_shutdown)
    server = LogbrokerServer((address, port), LogbrokerHandler)
    server.timeout = 0.25
    server.backend = os.getenv("LOGBROKER_NAME", os.uname().nodename)
    server.buffer = buffer
    server.database = database
    worker = BatchWorker(buffer, database)
    worker.thread.start()
    LOG.info("Listening on %s:%d backend=%s", address, port, server.backend)
    try:
        while not shutdown.is_set():
            server.handle_request()
    finally:
        server.server_close()
        worker.close()


if __name__ == "__main__":
    main()
