"""Serialize local launches, reserve resources, and track owned systemd units."""

import hashlib
import json
import os
import re
import socket
import subprocess
import uuid
from http.client import HTTPConnection, HTTPException

from atomic_files import write_json
from engines import HARNESSES, command, comfy_dir
from library import DATA, ROOT, STATE, lock, model_by_id, profile_for, read, verified
from resources import (
    available_after_reservations,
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
        return any(m.get("id") == row["model"] for m in payload.get("data", []))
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


def allocatable(rows, reuse=None):
    if reuse and not any(r["id"] == reuse and r["active"] for r in rows):
        raise ValueError("Reuse requires an active compatible instance")
    # Reservations from other devices still count against host memory.
    records = []
    for r in rows:
        if r["id"] == reuse:
            continue
        config = dict(r["profile"])
        if r.get("gpu") != gpu_id():
            config["gpu_required_mib"] = 0
        records.append(dict(r, profile=config))
    return available_after_reservations(hardware(), records, gpu_by_pid())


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


def start(args):
    model = model_by_id(args.model)
    if args.harness not in model["harnesses"]:
        raise ValueError("Selected harness cannot run this model")
    profile = profile_for(args.model, args.profile, args.context, args.sessions)
    assets = read(DATA / "assets.json")
    if not all(verified(name, assets[name]) for name in model["required"]):
        raise ValueError(
            "Run ai-vault verify " + args.model + " after staging the catalog assets"
        )
    identity = args.instance or (
        args.model[:28] + "-" + uuid.uuid4().hex[:6] if args.add else "primary"
    )
    service = unit(identity)
    with lock():
        rows = instances()
        if any(r["id"] == identity and r["active"] for r in rows):
            raise ValueError(
                "This instance is already active. Choose another name or stop it first."
            )
        check = admission(args.model, profile, rows)
        if not check["fits"]:
            raise ValueError(check["reason"])
        port = free_port(args.harness, rows)
        argv = command(model, args.harness, profile, port)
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
        environment["CUDA_VISIBLE_DEVICES"] = (
            "" if profile.get("cpu_only") else smi("--query-gpu=uuid")
        )
        for key in ("LD_LIBRARY_PATH", "AI_VAULT_H3_GGUF"):
            if key in os.environ:
                environment[key] = os.environ[key]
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
            model=args.model,
            harness=args.harness,
            profile=profile,
            context=profile["context"],
            sessions=profile["sessions"],
            port=port,
            url=f"http://127.0.0.1:{port}",
            gpu=gpu_id(),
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
    return dict(message="Starting local model", instance=identity, url=record["url"])


def stop(identity):
    with lock():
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
    return dict(
        message="Stopped selected Vault instances", instances=[r["id"] for r in targets]
    )
