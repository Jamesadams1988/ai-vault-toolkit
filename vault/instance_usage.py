"""Optional live instance counters from the pinned llama.cpp and NInfer /metrics endpoints."""

import concurrent.futures
import math
import subprocess
import time
from decimal import Decimal, InvalidOperation


# b12327 tools/server/server-task.cpp and 264e9f8 src/serve/serve_metrics.cpp.
_FIELDS = {
    b"llamacpp:prompt_tokens_total": "prompt_tokens",
    b"llamacpp:tokens_predicted_total": "generated_tokens",
    b"llamacpp:requests_processing": "active_requests",
    b"llamacpp:requests_deferred": "queued_requests",
    b"llamacpp:predicted_tokens_seconds": "decode_tps",
    b"llamacpp:prompt_tokens_seconds": "prefill_tps",
}
_CACHED_FIELD = {
    "llama": b"llamacpp:prompt_tokens_cached_total",
    "northcua": b"llamacpp:prompt_tokens_cached_total",
    "llama-inkling": b"ninfer:prefix_cache_hit_tokens_total",
}
_RATES = {"decode_tps", "prefill_tps"}
_MAX_BYTES = 96 * 1024
_MAX_SCRAPE_SECONDS = 0.25
_BATCH_SECONDS = 0.65


def parse_usage(payload, harness):
    """Extract only unlabelled engine totals and gauges. An absent field stays unknown."""
    usage = {}
    fields = {**_FIELDS, _CACHED_FIELD[harness]: "cached_prompt_tokens"}
    for line in payload.splitlines():
        parts = line.split()
        if len(parts) != 2 or parts[0] not in fields:
            continue
        field = fields[parts[0]]
        try:
            # Prometheus permits exponential notation, including for whole-token counts.
            if field not in _RATES:
                value = Decimal(parts[1].decode("ascii"))
                if (
                    not value.is_finite()
                    or not 0 <= value < 2**64
                    or value != value.to_integral_value()
                ):
                    continue
                value = int(value)
            else:
                value = float(parts[1])
                if not math.isfinite(value) or value < 0:
                    continue
        except (ValueError, InvalidOperation):
            continue
        usage[field] = value
    if _RATES.intersection(usage):
        # llama.cpp resets its rate buckets after every scrape. NInfer divides
        # lifetime engine counts by lifetime execution time for the same work.
        usage["rate_window"] = (
            "engine_lifetime" if harness == "llama-inkling" else "since_last_scrape"
        )
    return usage


def _scrape(port, harness, deadline):
    remaining = min(_MAX_SCRAPE_SECONDS, deadline - time.monotonic())
    if remaining <= 0.01:
        return {}
    # curl enforces a total deadline through connect, headers and body, supports
    # chunked responses, and caps bytes even when no Content-Length is sent.
    # -q ignores curlrc, '*' bypasses proxies and redirects are never followed.
    command = [
        "/usr/bin/curl",
        "-q",
        "--silent",
        "--fail",
        "--noproxy",
        "*",
        "--max-time",
        f"{remaining:.3f}",
        "--max-filesize",
        str(_MAX_BYTES),
        "--write-out",
        "\\n%{http_code} %{content_type}",
        f"http://127.0.0.1:{port}/metrics",
    ]
    try:
        reply = subprocess.run(
            command,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=remaining + 0.05,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return {}
    if reply.returncode:
        return {}
    body, _, trailer = reply.stdout.rpartition(b"\n")
    if (
        len(body) > _MAX_BYTES
        or trailer.split(b";", 1)[0].strip().lower() != b"200 text/plain"
    ):
        return {}
    return parse_usage(body, harness)


def attach_usage(instances):
    """Add available counters in place. Never use an instance URL or model alias for routing."""
    targets = {}
    for instance in instances:
        instance.pop("usage", None)
        port, harness = instance.get("port"), instance.get("harness")
        if (
            instance.get("ready")
            and instance.get("active", True)
            and harness in _CACHED_FIELD
            and type(port) is int
            and 0 < port < 65536
        ):
            targets.setdefault((port, harness), []).append(instance)
    if not targets:
        return instances
    deadline = time.monotonic() + _BATCH_SECONDS
    with concurrent.futures.ThreadPoolExecutor(
        max_workers=min(4, len(targets))
    ) as pool:
        pending = {
            pool.submit(_scrape, port, harness, deadline): records
            for (port, harness), records in targets.items()
        }
        for job in concurrent.futures.as_completed(pending):
            usage = job.result()
            if usage:
                for record in pending[job]:
                    record["usage"] = usage
    return instances
