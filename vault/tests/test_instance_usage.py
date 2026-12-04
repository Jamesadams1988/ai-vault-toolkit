import json
import sys
import threading
import time
import unittest
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import instance_usage


@contextmanager
def metrics_endpoint(body, status=200, content_type="text/plain; version=0.0.4"):
    received = []

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            received.append((self.command, self.path))
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_):
            pass

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = threading.Thread(
            target=server.serve_forever, kwargs={"poll_interval": 0.01}
        )
        thread.start()
        try:
            yield server.server_port, received
        finally:
            server.shutdown()
            thread.join()


def ready(port, harness="llama", **extra):
    return dict(
        model="same-model", active=True, ready=True, harness=harness, port=port, **extra
    )


class InstanceUsageTests(unittest.TestCase):
    def test_separate_ports_same_alias_keep_own_counts_and_rate_window(self):
        llama_body = (
            b"# TYPE llamacpp:prompt_tokens_total counter\n"
            b"llamacpp:prompt_tokens_total 4.5e2\nllamacpp:prompt_tokens_cached_total 12\n"
            b"llamacpp:tokens_predicted_total 54\nllamacpp:predicted_tokens_seconds 9.25\n"
            b"llamacpp:prompt_tokens_seconds 0\nllamacpp:requests_processing 0\n"
        )
        inkling_body = (
            b"llamacpp:tokens_predicted_total 17\nllamacpp:prompt_tokens_seconds 150.5\n"
            b"ninfer:prefix_cache_hit_tokens_total 3\n"
        )
        with (
            metrics_endpoint(llama_body) as (one, first),
            metrics_endpoint(inkling_body) as (two, second),
        ):
            instances = [ready(one, url="unrelated"), ready(two, "llama-inkling")]
            instance_usage.attach_usage(instances)
        self.assertEqual(first, [("GET", "/metrics")])
        self.assertEqual(second, [("GET", "/metrics")])
        self.assertEqual(
            instances[0]["usage"],
            dict(
                prompt_tokens=450,
                cached_prompt_tokens=12,
                generated_tokens=54,
                decode_tps=9.25,
                prefill_tps=0,
                active_requests=0,
                rate_window="since_last_scrape",
            ),
        )
        self.assertEqual(
            instances[1]["usage"],
            dict(
                generated_tokens=17,
                prefill_tps=150.5,
                cached_prompt_tokens=3,
                rate_window="engine_lifetime",
            ),
        )

    def test_skips_media_loading_and_unusable_ports_without_probes(self):
        items = [
            ready(8088, "comfy"),
            ready(8088, "speech"),
            ready("8088"),
            ready(-1),
            ready(True),
            ready(65536),
            dict(ready(8089), ready=False),
            dict(ready(8089), active=False),
        ]
        with patch.object(instance_usage, "_scrape") as scrape:
            self.assertIs(instance_usage.attach_usage(items), items)
            scrape.assert_not_called()
        self.assertTrue(all("usage" not in item for item in items))

    def test_unsupported_response_clears_previous_sample(self):
        body = json.dumps({"error": "Metrics are disabled"}).encode()
        with metrics_endpoint(body, 501, "application/json") as (port, _):
            instances = [ready(port, "northcua", usage={"active_requests": 8})]
            instance_usage.attach_usage(instances)
        self.assertNotIn("usage", instances[0])

    def test_oversized_or_other_mime_is_ignored(self):
        body = b"llamacpp:tokens_predicted_total 555\n"
        for text, mime in [(body.ljust(100_000), "text/plain"), (body, "text/html")]:
            with (
                self.subTest(mime=mime),
                metrics_endpoint(text, content_type=mime) as (port, _),
            ):
                instances = [ready(port)]
                instance_usage.attach_usage(instances)
                self.assertNotIn("usage", instances[0])

    def test_ignores_labels_unavailable_and_invalid_values(self):
        body = (
            b"llamacpp:requests_processing -2\nllamacpp:tokens_predicted_total 0.3\n"
            b"llamacpp:predicted_tokens_seconds +Inf\nllamacpp:prompt_tokens_seconds NaN\n"
            b'llamacpp:requests_processing{slot="one"} 1\nllamacpp:prompt_tokens_total 0\n'
        )
        self.assertEqual(
            instance_usage.parse_usage(body, "northcua"), {"prompt_tokens": 0}
        )

    def test_whole_counters_keep_precision(self):
        result = instance_usage.parse_usage(
            b"llamacpp:tokens_predicted_total 9007199254740993", "llama"
        )
        self.assertEqual(result, {"generated_tokens": 9007199254740993})

    def test_delayed_endpoint_has_bounded_cost(self):
        class Slow(BaseHTTPRequestHandler):
            def do_GET(self):
                time.sleep(1.5)

        with ThreadingHTTPServer(("127.0.0.1", 0), Slow) as server:
            thread = threading.Thread(
                target=server.serve_forever, kwargs={"poll_interval": 0.01}
            )
            thread.start()
            try:
                start = time.monotonic()
                result = instance_usage.attach_usage([ready(server.server_port)])
                self.assertNotIn("usage", result[0])
                self.assertLess(time.monotonic() - start, 1)
            finally:
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    unittest.main()
