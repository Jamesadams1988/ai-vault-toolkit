"""Single-GPU VRAM and host memory accounting for managed instances."""

import os
from pathlib import Path
import subprocess

RESERVE_MIB = 4096


def gpu_id():
    index = os.environ.get("AI_VAULT_GPU", "0")
    if not index.isdecimal():
        raise ValueError("AI_VAULT_GPU must be the numeric nvidia-smi device index")
    return index


def smi(query):
    return subprocess.check_output(
        ["nvidia-smi", "-i", gpu_id(), query, "--format=csv,noheader,nounits"],
        text=True,
        stderr=subprocess.DEVNULL,
        timeout=3,
    ).strip()


def hardware():
    result = dict(total_mib=None, used_mib=None, free_mib=None, available=False)
    try:
        total, used, free, utilization = map(
            int,
            smi(
                "--query-gpu=memory.total,memory.used,memory.free,utilization.gpu"
            ).split(","),
        )
        result.update(
            total_mib=total,
            used_mib=used,
            free_mib=free,
            utilization=utilization,
            available=True,
        )
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            if line.startswith("MemAvailable:"):
                result["host_available_bytes"] = int(line.split()[1]) * 1024
                break
    except OSError:
        pass
    return result


def gpu_by_pid():
    try:
        rows = smi("--query-compute-apps=pid,used_memory").splitlines()
        return {int(pid): int(mem) for pid, mem in (line.split(",") for line in rows)}
    except (OSError, ValueError, subprocess.SubprocessError):
        return {}


def host_anon_by_pid(instances):
    result = {}
    for instance in instances:
        pid = instance.get("pid", 0)
        if not pid:
            continue
        try:
            for line in Path(f"/proc/{pid}/status").read_text().splitlines():
                if line.startswith("RssAnon:"):
                    result[pid] = int(line.split()[1]) * 1024
                    break
        except (OSError, ValueError):
            pass
    return result


def available_after_reservations(resources, instances, usage):
    result = dict(resources)
    reserved = 0
    host_reserved = 0
    anonymous = host_anon_by_pid(instances)
    for instance in instances:
        if not instance.get("active"):
            continue
        expected = instance.get("profile", {}).get("gpu_required_mib")
        if expected is not None:
            reserved += max(0, expected - usage.get(instance.get("pid"), 0))
        host_expected = instance.get("profile", {}).get("host_required_bytes")
        if host_expected is not None:
            host_reserved += max(
                0, host_expected - anonymous.get(instance.get("pid"), 0)
            )
    if result.get("free_mib") is not None:
        result["free_mib"] = max(0, result["free_mib"] - reserved)
    if result.get("host_available_bytes") is not None:
        result["host_available_bytes"] = max(
            0, result["host_available_bytes"] - host_reserved
        )
    result["host_reserved_bytes"] = host_reserved
    result["reserved_mib"] = reserved
    return result


def fit(profile, resources):
    required = profile.get("gpu_required_mib")
    if required is None:
        return dict(
            fits=False,
            measured=False,
            required_mib=None,
            code="unmeasured_profile",
            reason="Register the measured memory budget for this preset with ai-vault calibrate",
        )
    free = resources.get("free_mib")
    if free is None and not profile.get("cpu_only"):
        return dict(
            fits=False,
            measured=True,
            required_mib=required,
            code="gpu_telemetry_unavailable",
            reason="GPU resource information unavailable",
        )
    host_required = profile.get("host_required_bytes")
    if host_required is not None:
        available = resources.get("host_available_bytes")
        if available is None:
            return dict(
                fits=False,
                measured=True,
                required_mib=required,
                code="host_telemetry_unavailable",
                reason="Host RAM information unavailable",
            )
        if host_required + 2 * 1024**3 > available:
            return dict(
                fits=False,
                measured=True,
                required_mib=required,
                code="insufficient_ram",
                reason="Not enough available RAM for this measured profile and running instances",
            )
    okay = bool(profile.get("cpu_only")) or required + RESERVE_MIB <= free
    return dict(
        fits=okay,
        measured=True,
        required_mib=required,
        code=None if okay else "insufficient_vram",
        reason=""
        if okay
        else "Not enough free VRAM with current workloads and reserved headroom",
    )
