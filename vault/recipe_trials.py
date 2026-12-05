"""Run a bounded generation in an owned transient service and sample its memory."""

import base64
import concurrent.futures
from contextlib import contextmanager
from http.client import HTTPConnection, HTTPException
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import uuid

from engines import binary, command
from instances import engine_environment, free_port, unit
from library import DATA, STATE, asset_path, read, verify
import storage
from resources import hardware

MIB = 1024**2


def request(port, path, body=None, timeout=5, raw=False):
    conn = HTTPConnection("127.0.0.1", port, timeout=max(0.05, timeout))
    try:
        data = json.dumps(body).encode() if body is not None else None
        conn.request(
            "POST" if data else "GET", path, data, {"Content-Type": "application/json"}
        )
        response = conn.getresponse()
        content = response.read(2 * MIB)
        if response.status != 200:
            raise ValueError(
                f"Local endpoint {path} returned {response.status}: {content[:400].decode(errors='replace')}"
            )
        return content if raw else json.loads(content)
    finally:
        conn.close()


def remaining(deadline):
    seconds = deadline - time.monotonic()
    if seconds <= 0:
        raise ValueError("The local generation trial reached its time limit")
    return seconds


def import_ollama(model, p, port, folder, deadline):
    # The Ollama daemon uses a private content store. The import is local and idempotent.
    weights = asset_path(model["model"])
    description = folder / "Modelfile"
    # A fixed safe basename also handles spaces and Modelfile metacharacters in vault paths.
    (folder / "weights.gguf").symlink_to(weights)
    description.write_text(
        "FROM ./weights.gguf\n"
        + f"PARAMETER num_ctx {p['context']}\nPARAMETER num_thread {p['threads']}\n"
        + f"PARAMETER num_batch {p['batch']}\n"
        + ("PARAMETER num_gpu 0\n" if p.get("cpu_only") else "")
    )
    proc = subprocess.run(
        [
            binary("AI_VAULT_OLLAMA", "ollama"),
            "create",
            p["api_model"],
            "-f",
            str(description),
        ],
        cwd=folder,
        env=dict(os.environ, OLLAMA_HOST=f"127.0.0.1:{port}", OLLAMA_NO_CLOUD="1"),
        capture_output=True,
        text=True,
        timeout=remaining(deadline),
    )
    if proc.returncode:
        raise ValueError("Ollama import failed: " + (proc.stderr or proc.stdout)[-500:])


def parallel_generation(port, p, deadline):
    """Time a synchronized, bounded batch and verify simultaneous server slots."""
    from threading import Barrier

    sessions = p["sessions"]
    slots = request(port, "/slots", timeout=remaining(deadline))
    if len(slots) < sessions or any(slot.get("n_ctx", 0) < p["context"] for slot in slots[:sessions]):
        raise ValueError("The server did not allocate the requested context to each session.")
    gate = Barrier(sessions + 1)
    def completion(slot):
        gate.wait(timeout=remaining(deadline))
        response = request(port, "/completion", {
            "prompt": f"Session {slot}. Count upwards in English words from one.",
            "id_slot": slot, "n_predict": min(128, p["context"] // 2),
            "temperature": 0, "ignore_eos": True, "cache_prompt": False
        }, timeout=remaining(deadline))
        if response.get("id_slot") != slot or response.get("truncated") or not response.get("content"):
            raise ValueError("A benchmark session did not finish in its assigned slot.")
        tokens = response.get("tokens_predicted")
        if type(tokens) is not int or tokens <= 0:
            raise ValueError("The engine did not report generated tokens for each session.")
        return tokens

    with concurrent.futures.ThreadPoolExecutor(max_workers=sessions) as workers:
        replies = [workers.submit(completion, slot["id"]) for slot in slots[:sessions]]
        started = time.monotonic()
        gate.wait(timeout=remaining(deadline))
        peak = 1 if sessions == 1 else 0
        while sessions > 1 and not all(reply.done() for reply in replies):
            current = request(port, "/slots", timeout=remaining(deadline))
            peak = max(peak, sum(bool(s.get("is_processing")) for s in current))
            if peak >= sessions:
                break
            time.sleep(.003)
        tokens = [reply.result(timeout=remaining(deadline)) for reply in replies]
        elapsed = time.monotonic() - started
    if peak < sessions:
        raise ValueError(f"Only {peak} of {sessions} simultaneous sessions were observed.")
    return dict(evidence="concurrent-short-prompt" if sessions > 1 else "short-prompt", output_tokens=sum(tokens), elapsed_seconds=elapsed,
                sessions_verified=peak, allocated_context=p["context"],
                tokens_per_second=round(sum(tokens) / elapsed, 3))


def generate(model, p, port, folder, deadline):
    engine = p["recipe_engine"]
    if engine == "comfy":
        graph = read(DATA / "workflows" / (model["id"] + ".json"))
        started = time.monotonic()
        job = request(port, "/prompt", {"prompt": graph}, remaining(deadline))[
            "prompt_id"
        ]
        while remaining(deadline):
            result = request(port, "/history/" + job, timeout=remaining(deadline)).get(
                job, {}
            )
            if result.get("status", {}).get("status_str") == "error":
                raise ValueError(f"The {model['id']} workflow failed during generation")
            if result.get("status", {}).get("completed") and result.get("outputs"):
                if not any(
                    f.is_file() and f.stat().st_size
                    for f in (folder / "outputs").rglob("*")
                ):
                    raise ValueError("ComfyUI completed without writing a generation")
                return dict(
                    elapsed_seconds=time.monotonic() - started,
                    evidence="workflow-generation",
                )
            time.sleep(0.2)
    if engine == "speech":
        started = time.monotonic()
        job = request(
            port,
            "/gradio_api/call/generate",
            {"data": ["Hello from the local vault."]},
            remaining(deadline),
        )["event_id"]
        result = request(
            port,
            "/gradio_api/call/generate/" + job,
            timeout=remaining(deadline),
            raw=True,
        )
        if b"event: complete" not in result or not any(
            f.stat().st_size > 44 for f in (folder / "outputs").glob("*.wav")
        ):
            raise ValueError("The speech trial did not produce a WAV file")
        return dict(
            elapsed_seconds=time.monotonic() - started, evidence="speech-generation"
        )
    if engine == "ollama":
        import_ollama(model, p, port, folder, deadline)
    # Warm up before timing. Every engine gets the same prompt and output limit.
    for prompt, count in (
        ("Hello", 2),
        ("Count upward from one in English words, separated by spaces.", 24),
    ):
        if count != 2 and engine == "llama":
            return parallel_generation(port, p, deadline)
        started = time.monotonic()
        data = request(
            port,
            "/v1/chat/completions",
            {
                "model": p["api_model"],
                "messages": [{"role": "user", "content": prompt}],
                "max_tokens": count,
                "temperature": 0,
                "stream": False,
            },
            remaining(deadline),
        )
        elapsed = time.monotonic() - started
        message = data["choices"][0]["message"]
        if not (
            message.get("content")
            or message.get("reasoning_content")
            or message.get("reasoning")
        ):
            if count == 2:
                continue
            raise ValueError("No generated content in the local chat response")
    tokens = data.get("usage", {}).get("completion_tokens")
    if type(tokens) is not int or tokens < 1:
        raise ValueError("The engine did not report the output token count")
    return dict(
        evidence="short-prompt",
        output_tokens=tokens,
        elapsed_seconds=elapsed,
        tokens_per_second=round(tokens / elapsed, 3),
    )


def peak_rss(cgroup):
    # Pages charged to another cgroup (e.g. a previously cached GGUF) may
    # contribute nothing to this service's MemoryPeak but are resident for it.
    if not cgroup or not cgroup.startswith("/"):
        return 0
    directory = Path("/sys/fs/cgroup") / cgroup.lstrip("/")
    peak = 0
    try:
        for pid in (directory / "cgroup.procs").read_text().splitlines():
            try:
                status = Path("/proc") / pid / "status"
                for line in status.read_text().splitlines():
                    if line.startswith("VmHWM:"):
                        peak += int(line.split()[1]) * 1024
                        break
            except (OSError, ValueError):
                continue
    except OSError:
        pass
    return peak


def service_fields(service):
    result = subprocess.run(
        [
            "systemctl",
            "--user",
            "show",
            service,
            "--property=ControlGroup,ActiveState,MemoryCurrent,MemoryPeak,Result",
        ],
        capture_output=True,
        text=True,
        timeout=4,
    )
    return dict(
        line.split("=", 1) for line in result.stdout.splitlines() if "=" in line
    )


@contextmanager
def service(model, profile, port, folder, deadline):
    name = unit("probe-" + uuid.uuid4().hex[:12])
    log = folder / "engine.log"
    log.touch(mode=0o600)
    if storage.config().get("libraries"):
        verify(model["id"])
    args = command(model, profile["recipe_engine"], profile, port)
    env = engine_environment(profile["recipe_engine"], profile, port, args[0])
    env["TMPDIR"] = str(folder)
    if profile["recipe_engine"] == "speech":
        env["AI_VAULT_SPEECH_WEIGHTS"] = str(storage.bundle_directory(model))
        env["GRADIO_TEMP_DIR"] = str(folder / "gradio")
    if profile["recipe_engine"] == "comfy":
        args.extend(["--temp-directory", str(folder / "comfy-temp")])
    options = [
        "systemd-run",
        "--user",
        "--quiet",
        "--collect",
        "--service-type=exec",
        "--unit=" + name,
        "--property=LimitCORE=0",
        "--property=TimeoutStopSec=3",
        "--property=RuntimeMaxSec=" + str(int(remaining(deadline)) + 1),
        "--property=MemoryAccounting=yes",
        "--property=StandardOutput=append:" + str(log),
        "--property=StandardError=append:" + str(log),
    ]
    try:
        started = subprocess.run(
            [
                *options,
                *("--setenv=" + k + "=" + v for k, v in env.items()),
                "--",
                *args,
            ],
            capture_output=True,
            text=True,
            timeout=min(15, remaining(deadline)),
        )
        if started.returncode:
            raise ValueError(
                started.stderr.strip()
                or "User systemd manager could not start the trial"
            )
        yield name, log
    finally:
        stopped = subprocess.run(
            ["systemctl", "--user", "stop", name],
            capture_output=True,
            text=True,
            timeout=12,
        )
        if stopped.returncode and service_fields(name).get("ActiveState") not in (
            "inactive",
            "failed",
        ):
            raise ValueError(
                "Could not stop the local generation trial: " + stopped.stderr.strip()
            )


def trial(model, profile, available, rows, timeout):
    from optimization_jobs import progress

    engine = profile["recipe_engine"]
    port = free_port(engine, rows)
    baseline = hardware()
    deadline = time.monotonic() + timeout
    host_peak = gpu_peak = 0
    reserve = profile["reserve_mib"]
    state_dir = STATE / "trials"
    state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="trial-", dir=state_dir) as temp:
        folder = Path(temp)
        p = dict(profile, trial_output=str(folder / "outputs"))
        if engine == "comfy":
            # The Wan image-to-video presets expect this input. Use a fixture
            # in the temporary trial folder so benchmarking never uses personal images.
            test_input = folder / "inputs"
            test_input.mkdir()
            (test_input / "reference.png").write_bytes(
                base64.b64decode(
                    "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAIAAAAlC+aJAAAAeklEQVR4nO3PUQkAIBTAwNcfq5jJKobw4xAGC3Cbtc/XDRc0oAUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjSgBQ1oQQNa0IAWNKAFDWhBA1rQgBY0oAUNaEEDWtCAFjSgBQ1oQQNa8NgFXYaB8Pgm0MkAAAAASUVORK5CYII="
                )
            )
            p["trial_input"] = str(test_input)
            (folder / "comfy-user").mkdir()
            p["trial_user"] = str(folder / "comfy-user")
        progress("Loading engine", "Starting the trial service and sampling GPU and host memory.")
        # Stop the service before joining a generation request if the guard trips.
        with (
            concurrent.futures.ThreadPoolExecutor(max_workers=1) as worker,
            service(model, p, port, folder, deadline) as (name, log),
        ):
            job = None
            while remaining(deadline):
                status = service_fields(name)
                if status.get("ActiveState") not in ("active", "activating"):
                    with log.open("rb") as stream:
                        stream.seek(max(0, log.stat().st_size - 800))
                        tail = stream.read().decode(errors="replace").strip()
                    raise ValueError("Trial engine exited. " + tail)
                observed = hardware()
                cpu_only = p.get("cpu_only", False)
                for key in ("MemoryPeak", "MemoryCurrent"):
                    if status.get(key, "").isdecimal():
                        host_peak = max(host_peak, int(status[key]))
                host_peak = max(host_peak, peak_rss(status.get("ControlGroup")))
                if (
                    observed.get("host_available_bytes") or 0
                ) < 2 * 1024**3 + available.get("host_reserved_bytes", 0):
                    raise ValueError("Stopped trial to preserve host RAM headroom")
                if not cpu_only:
                    free = observed.get("free_mib")
                    if free is None or free < reserve + available.get(
                        "reserved_mib", 0
                    ):
                        raise ValueError(
                            "Stopped trial to preserve graphics memory headroom"
                        )
                    gpu_peak = max(gpu_peak, baseline["free_mib"] - free)
                if job:
                    if job.done():
                        result = job.result()
                        if not host_peak:
                            raise ValueError(
                                "The user service manager did not provide memory accounting"
                            )
                        if not cpu_only and not gpu_peak:
                            raise ValueError(
                                "No GPU memory allocation observed; use a CPU recipe or check the engine backend"
                            )
                        return dict(
                            result,
                            gpu_required_mib=gpu_peak,
                            host_required_bytes=host_peak,
                        )
                else:
                    path = {
                        "ollama": "/api/version",
                        "comfy": "/system_stats",
                        "speech": "/",
                    }.get(engine, "/v1/models")
                    try:
                        reply = request(port, path, timeout=0.2, raw=engine == "speech")
                        if engine in ("llama", "strata", "northcua", "llama-inkling"):
                            if p["api_model"] not in [
                                m.get("id") for m in reply.get("data", [])
                            ]:
                                raise ValueError("Model is loading")
                    except (OSError, ValueError, HTTPException):
                        pass
                    else:
                        progress("Generating", "Engine ready. Running the benchmark workload and measuring peak memory.")
                        job = worker.submit(generate, model, p, port, folder, deadline)
                time.sleep(0.15)
