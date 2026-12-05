"""Serialize local launches, reserve resources, and track owned systemd units."""

from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import uuid
from http.client import HTTPConnection, HTTPException

from atomic_files import write_json
from engines import HARNESSES, command, comfy_dir, llama_library_path
from library import ROOT, STATE, assets, lock, model_by_id, profile_for, read, verified, verify
import storage
from resources import (
    available_after_reservations,
    device_identity,
    fit,
    gpu_by_pid,
    gpu_id,
    hardware,
    smi,
)


def unit(identity):
    if not identity or not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,47}", identity):
        raise ValueError(
            "Instance names allow up to 48 lowercase letters, digits or hyphens"
        )
    namespace = hashlib.sha256(str(STATE).encode()).hexdigest()[:16]
    return f"ai-vault-toolkit-{namespace}-{identity}.service"


def local_ready(row):
    harness = row["harness"]
    endpoint = (
        "/system_stats"
        if harness == "comfy"
        else "/"
        if harness == "speech"
        else "/v1/models"
    )
    connection = HTTPConnection("127.0.0.1", row["port"], timeout=0.35)
    try:
        connection.request("GET", endpoint)
        response = connection.getresponse()
        if response.status != 200:
            return False
        content = response.read(262144)
        if harness == "speech":
            return bool(content)
        payload = json.loads(content)
        if harness == "comfy":
            return "system" in payload
        return any(
            m.get("id") == row.get("api_model", row["model"])
            for m in payload.get("data", [])
        )
    except (OSError, ValueError, KeyError, HTTPException):
        return False
    finally:
        connection.close()


def instances():
    rows = []
    for path in sorted((STATE / "instances").glob("*.json")):
        row = read(path)
        if row["id"] != path.stem:
            raise ValueError("Invalid instance record")
        proc = subprocess.run(
            [
                "systemctl",
                "--user",
                "show",
                unit(row["id"]),
                "--property=ActiveState,LoadState,MainPID,Result",
            ],
            capture_output=True,
            text=True,
            timeout=5,
        )
        fields = dict(
            line.split("=", 1) for line in proc.stdout.splitlines() if "=" in line
        )
        if proc.returncode and fields.get("LoadState") != "not-found":
            raise ValueError(
                "User systemd manager unavailable. Check systemctl --user status."
            )
        state = fields.get("ActiveState", "inactive")
        if state in ("inactive", "failed"):
            if state == "failed":
                rows.append(
                    dict(
                        row,
                        active=False,
                        ready=False,
                        state=state,
                        result=fields.get("Result", "failed"),
                    )
                )
            continue
        row.update(
            active=True, pid=int(fields.get("MainPID") or 0), state=state, ready=False
        )
        row["ready"] = local_ready(row)
        rows.append(row)
    return rows


def allocatable(rows, reuse=None, *, device=None, usage=None, anonymous=None):
    if reuse and not any(r["id"] == reuse and r["active"] for r in rows):
        raise ValueError("Reuse requires an active compatible instance")
    # Reservations from other devices still count against host memory.
    records = []
    for r in rows:
        if r["id"] == reuse:
            continue
        config = dict(r["profile"])
        if r.get("gpu") != gpu_id():
            # A different integrated GPU still draws its pending allocations from RAM.
            if (r.get("device") or {}).get("unified_memory"):
                config["host_required_bytes"] = config.get("host_required_bytes", 0) + (
                    config.get("gpu_required_mib", 0) * 1024**2
                )
            config["gpu_required_mib"] = 0
        records.append(dict(r, profile=config))
    if device is None:
        device = hardware()
    if usage is None:
        usage = gpu_by_pid() if device.get("gpu_api", "nvidia-smi") == "nvidia-smi" else {}
    return available_after_reservations(device, records, usage, anonymous)


def admission(model, profile, rows, reuse=None):
    if reuse:
        target = next((r for r in rows if r["id"] == reuse and r.get("ready")), None)
        if (
            not target
            or target["model"] != model
            or target["profile"]["id"] != profile["id"]
            or target.get("gpu") != gpu_id()
        ):
            raise ValueError(
                "Reuse requires a ready instance of this exact model, profile and GPU"
            )
        # Its own live allocation is already reflected in free memory.
        existing_gpu = gpu_by_pid().get(target["pid"], 0)
        from resources import host_anon_by_pid

        existing_host = host_anon_by_pid([target]).get(target["pid"], 0)
        profile = dict(profile)
        if "gpu_required_mib" in profile:
            profile["gpu_required_mib"] = max(
                0, profile["gpu_required_mib"] - existing_gpu
            )
        if "host_required_bytes" in profile:
            profile["host_required_bytes"] = max(
                0, profile["host_required_bytes"] - existing_host
            )
    return fit(profile, allocatable(rows, reuse))


def free_port(harness, rows):
    first = HARNESSES[harness][1]
    taken = {r["port"] for r in rows if r["active"]}
    for port in range(first, first + 16):
        if port in taken:
            continue
        with socket.socket() as sock:
            try:
                sock.bind(("127.0.0.1", port))
                return port
            except OSError:
                continue
    raise ValueError("All local ports for this harness are busy")


@contextmanager
def performance_lock(tuning=False):
    """Allow concurrent normal starts. Keep their allocations out of tuning trials."""
    STATE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (STATE / "performance.lock").open("a") as handle:
        try:
            fcntl.flock(
                handle, (fcntl.LOCK_EX if tuning else fcntl.LOCK_SH) | fcntl.LOCK_NB
            )
        except BlockingIOError as error:
            raise ValueError(
                "A local launch or optimization is in progress. Retry when it finishes."
            ) from error
        yield


def engine_environment(harness, profile, port, executable=None, device=None):
    environment = dict(
        AI_VAULT_ROOT=str(ROOT),
        AI_VAULT_PORT=str(port),
        AI_VAULT_COMFY_DIR=str(comfy_dir()),
        HF_HUB_OFFLINE="1",
        TRANSFORMERS_OFFLINE="1",
        HF_HUB_DISABLE_TELEMETRY="1",
        GRADIO_ANALYTICS_ENABLED="False",
        DO_NOT_TRACK="1",
    )
    for key in (
        "LD_LIBRARY_PATH",
        "AI_VAULT_H3_GGUF",
        "CUDA_VISIBLE_DEVICES",
        "HIP_VISIBLE_DEVICES",
        "ROCR_VISIBLE_DEVICES",
        "GGML_VK_VISIBLE_DEVICES",
        "ONEAPI_DEVICE_SELECTOR",
        "STRATA_PYTHON",
        "STRATA_COMPONENTS_DIR",
    ):
        if key in os.environ:
            environment[key] = os.environ[key]
    if harness in ("llama", "northcua") and executable:
        paths = llama_library_path(executable, environment.get("LD_LIBRARY_PATH", ""))
        if paths:
            environment["LD_LIBRARY_PATH"] = paths
    if device is None:
        device = hardware()
    backend = device.get("backend")
    if device.get("gpu_api") == "vulkan":
        environment["GGML_VK_VISIBLE_DEVICES"] = gpu_id()
    elif backend == "nvidia" and not profile.get("cpu_only"):
        try:
            environment["CUDA_VISIBLE_DEVICES"] = smi("--query-gpu=uuid")
        except (OSError, ValueError, subprocess.SubprocessError):
            environment["CUDA_VISIBLE_DEVICES"] = gpu_id()
    if backend == "amd" and not any(
        k in environment for k in ("HIP_VISIBLE_DEVICES", "ROCR_VISIBLE_DEVICES")
    ):
        environment["ROCR_VISIBLE_DEVICES"] = gpu_id()
    if profile.get("cpu_only"):
        environment.update(
            CUDA_VISIBLE_DEVICES="",
            ROCR_VISIBLE_DEVICES="-1",
            GGML_VK_VISIBLE_DEVICES="-1",
        )
    if harness == "speech":
        environment["AI_VAULT_SPEECH_DEVICE"] = (
            "cpu" if profile.get("cpu_only") else "cuda"
        )
        environment["AI_VAULT_OUTPUT"] = str(
            profile.get("trial_output") or ROOT / "outputs"
        )
    if harness == "ollama":
        environment.update(
            OLLAMA_HOST=f"127.0.0.1:{port}",
            OLLAMA_MODELS=str(STATE / "ollama/models"),
            OLLAMA_NO_CLOUD="1",
            OLLAMA_NUM_PARALLEL="1",
            OLLAMA_GPU_OVERHEAD=str(profile.get("reserve_mib", 4096) * 1024**2),
        )
    return environment


def start(args):
    model = model_by_id(args.model)
    if args.harness in ("ollama", "strata") or (
        model.get("source_repo") and not args.profile
    ):
        from recipes import run

        if args.profile or args.context or args.sessions != 1:
            raise ValueError(
                "Use ai-vault optimize to measure the desired context for this engine."
            )
        instance = args.instance or (
            model["id"][:28] + "-" + uuid.uuid4().hex[:6] if args.add else None
        )
        return run(model["id"], args.harness, instance)
    if args.harness not in model["harnesses"]:
        raise ValueError("Selected harness cannot run this model")
    profile = profile_for(args.model, args.profile, args.context, args.sessions)
    return start_configured(model, args.harness, profile, args.instance, args.add)


def start_configured(model, harness, profile, instance=None, add=False):
    with performance_lock(), lock():
        return start_locked(model, harness, profile, instance, add)


def start_locked(model, harness, profile, instance=None, add=False):
    """Launch while the caller holds both the performance and controller locks."""
    identity = instance or (
        model["id"][:28] + "-" + uuid.uuid4().hex[:6] if add else "primary"
    )
    service = unit(identity)
    files = assets()
    if not all(verified(n, files[n]) for n in model["required"]):
        raise ValueError(
            "Download or verify every required model file before starting."
        )
    if profile.get("recipe_engine"):
        from hub import selected_adapter

        selected = selected_adapter(model["id"])
        if (selected["id"] if selected else None) != profile.get("adapter"):
            raise ValueError(
                "The adapter selection changed. Choose its measured recipe."
            )
    rows = instances()
    active = next((r for r in rows if r["id"] == identity and r["active"]), None)
    if active:
        if (
            profile.get("recipe_engine")
            and active["harness"] == harness
            and active["model"] == model["id"]
            and active["profile"]["id"] == profile["id"]
        ):
            return dict(
                message="Reusing optimized local instance",
                instance=identity,
                url=active["url"],
                api_model=active["api_model"],
                api_path=active["api_path"],
            )
        raise ValueError(
            "This instance is already active. Choose another name or stop it first."
        )
    check = admission(model["id"], profile, rows)
    if not check["fits"]:
        raise ValueError(check["reason"])
    # Archive-side receipts support fast inventory. Bind the first launch to
    # bytes independently hashed by this installation before passing any file to an engine.
    if storage.config().get("libraries"):
        verify(model["id"])
    port = free_port(harness, rows)
    argv = command(model, harness, profile, port)
    device = hardware()
    environment = engine_environment(harness, profile, port, argv[0], device)
    scratch = STATE / "runtime-temp" / identity
    if scratch.is_symlink() or scratch.parent.is_symlink():
        raise ValueError("The instance scratch path must be a local directory.")
    scratch.mkdir(mode=0o700, parents=True, exist_ok=True)
    environment["TMPDIR"] = str(scratch)
    if harness == "speech":
        environment["AI_VAULT_SPEECH_WEIGHTS"] = str(storage.bundle_directory(model))
        environment["GRADIO_TEMP_DIR"] = str(scratch / "gradio")
    if harness == "comfy" and not profile.get("trial_input"):
        argv.extend(["--temp-directory", str(scratch / "comfy")])
    (ROOT / "logs").mkdir(parents=True, exist_ok=True, mode=0o700)
    log = ROOT / "logs" / (identity + ".log")
    log.touch(mode=0o600, exist_ok=True)
    options = [
        "systemd-run",
        "--user",
        "--quiet",
        "--collect",
        "--service-type=exec",
        "--unit=" + service,
        "--property=LimitCORE=0",
        "--property=TimeoutStopSec=30",
        "--property=StandardOutput=append:" + str(log),
        "--property=StandardError=append:" + str(log),
    ]
    record = dict(
        id=identity,
        model=model["id"],
        harness=harness,
        profile=profile,
        context=profile["context"],
        sessions=profile["sessions"],
        port=port,
        url=f"http://127.0.0.1:{port}",
        gpu=gpu_id(),
        device=device_identity(device),
        api_model=profile.get("api_model", model["id"]),
        scratch_managed=True,
        api_path="/v1" if harness not in ("comfy", "speech") else None,
    )
    path = STATE / "instances" / (identity + ".json")
    # Publish first so a controller interruption after systemd accepts the unit
    # cannot orphan a running service. An inactive record is ignored on retry.
    write_json(path, record)
    result = subprocess.run(
        [
            *options,
            *("--setenv=" + k + "=" + v for k, v in environment.items()),
            "--",
            *argv,
        ],
        capture_output=True,
        text=True,
        timeout=30,
    )
    if result.returncode:
        raise ValueError(result.stderr.strip() or "systemd could not launch engine")
    return dict(
        message="Starting local model",
        instance=identity,
        url=record["url"],
        api_model=record["api_model"],
        api_path=record["api_path"],
    )


def stop(identity):
    with lock():
        return stop_locked(identity)


def stop_locked(identity):
    rows = instances()
    if identity is not None:
        unit(identity)
        if not any(r["id"] == identity for r in rows):
            return dict(message="Instance is inactive")
    targets = [r for r in rows if (identity is None or r["id"] == identity)]
    for row in targets:
        subprocess.run(
            ["systemctl", "--user", "stop", unit(row["id"])],
            check=True,
            timeout=45,
            capture_output=True,
        )
        if row.get("scratch_managed") and storage.config().get("cleanup_on_unload"):
            scratch = STATE / "runtime-temp" / row["id"]
            if scratch.is_dir() and not scratch.is_symlink() and not scratch.parent.is_symlink():
                shutil.rmtree(scratch)
    return dict(
        message="Stopped selected Vault instances", instances=[r["id"] for r in targets]
    )
