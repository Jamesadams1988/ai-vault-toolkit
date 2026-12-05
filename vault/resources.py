"""Local memory and storage accounting for the selected device and user session."""

import os
import platform
import shutil
import subprocess
from pathlib import Path

RESERVE_MIB = 4096
HOST_RESERVE_BYTES = 2 * 1024**3


def gpu_id():
    index = os.environ.get("AI_VAULT_GPU", "0")
    if not index.isdecimal():
        raise ValueError("AI_VAULT_GPU must be a numeric device index")
    return index


def device_identity(device):
    """Comparable local hardware details for measured workspace profiles."""
    return {key: device.get(key) for key in (
        "architecture", "backend", "device_name", "gpu_api", "unified_memory",
        "total_mib", "host_total_bytes",
    )}


def smi(query):
    return subprocess.check_output(
        ["nvidia-smi", "-i", gpu_id(), query, "--format=csv,noheader,nounits"],
        text=True,
        stderr=subprocess.DEVNULL,
        timeout=3,
    ).strip()


def cgroup_limits(root, relative):
    """Tightest hard RAM limit and remaining allowance in a cgroup v2 ancestry."""
    root = Path(root)
    group = (root / relative.lstrip("/")).resolve()
    limit = available = None
    while group.is_relative_to(root):
        try:
            maximum = int((group / "memory.max").read_text())
            used = int((group / "memory.current").read_text())
            limit = min(limit, maximum) if limit is not None else maximum
            left = max(0, maximum - used)
            available = min(available, left) if available is not None else left
        except (OSError, ValueError):
            pass
        if group == root:
            break
        group = group.parent
    return limit, available


def disk_free(root):
    path = Path(root).expanduser().resolve()
    while not path.exists() and path != path.parent:
        path = path.parent
    try:
        return shutil.disk_usage(path).free
    except OSError:
        return None


def storage_type(root):
    target = Path(root).expanduser().resolve()
    longest = 0
    found = "unknown"
    try:
        for line in Path("/proc/self/mountinfo").read_text().splitlines():
            fields, _, fs = line.partition(" - ")
            mount = fields.split()[4]
            # Linux escapes whitespace and literal backslashes in mountinfo.
            for code, char in (
                (r"\040", " "),
                (r"\011", "\t"),
                (r"\012", "\n"),
                (r"\134", "\\"),
            ):
                mount = mount.replace(code, char)
            if len(mount) >= longest and target.is_relative_to(mount):
                longest = len(mount)
                found = fs.split()[0]
    except (OSError, IndexError):
        pass
    return found


def _accelerator():
    backend = os.environ.get("AI_VAULT_BACKEND", "auto").lower()
    if backend not in ("auto", "cpu", "nvidia", "amd", "intel", "apple", "vulkan"):
        raise ValueError("Unknown AI_VAULT_BACKEND")
    if backend == "cpu":
        return {}
    if backend in ("auto", "nvidia"):
        try:
            line = smi(
                "--query-gpu=memory.total,memory.used,memory.free,utilization.gpu,name"
            )
            total, used, free, util, name = line.split(",", 4)
            return dict(
                total_mib=int(total),
                used_mib=int(used),
                free_mib=int(free),
                utilization=int(util),
                device_name=name.strip(),
                backend="nvidia",
                gpu_api="nvidia-smi",
                available=True,
            )
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
    # Vulkan distinguishes shared-memory adapters from discrete devices and reports
    # a live heap budget on drivers implementing VK_EXT_memory_budget.
    from vulkan_memory import gpu

    try:
        result = gpu(int(gpu_id()), None if backend in ("auto", "vulkan") else backend)
    except (OSError, AttributeError):
        result = {}
    if result.get("available") or result.get("unified_memory"):
        return result
    # AMD's kernel memory counters also work on compute-only machines without Vulkan.
    if backend in ("auto", "amd"):
        cards = []
        for card in Path("/sys/class/drm").glob("card[0-9]*"):
            if not card.name[4:].isdecimal():
                continue
            try:
                if (card / "device/vendor").read_text().strip() == "0x1002":
                    cards.append(card)
            except OSError:
                pass
        cards.sort(key=lambda p: int(p.name[4:]))
        if int(gpu_id()) < len(cards):
            dev = cards[int(gpu_id())] / "device"
            try:
                total = int((dev / "mem_info_vram_total").read_text())
                used = int((dev / "mem_info_vram_used").read_text())
                if total > 0:
                    return dict(
                        backend="amd",
                        gpu_api="sysfs",
                        device_name="AMD GPU",
                        total_mib=total >> 20,
                        free_mib=max(0, total - used) >> 20,
                        used_mib=used >> 20,
                        available=True,
                    )
            except (OSError, ValueError):
                pass
    return result


def hardware():
    from library import download_root
    root = download_root()
    try:
        free = disk_free(download_root(write=True))
    except ValueError:
        free = None

    result = dict(
        total_mib=None,
        used_mib=None,
        free_mib=None,
        host_available_bytes=None,
        host_total_bytes=None,
        available=False,
        backend="cpu",
        gpu_api="cpu",
        unified_memory=False,
        device_name="CPU",
        reserve_mib=RESERVE_MIB,
        disk_free_bytes=free,
        disk_memory_backed=storage_type(root) in ("tmpfs", "ramfs"),
        architecture=platform.machine(),
    )
    result.update(_accelerator())
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            label, _, value = line.partition(":")
            key = {
                "MemAvailable": "host_available_bytes",
                "MemTotal": "host_total_bytes",
            }.get(label)
            if key:
                result[key] = int(value.split()[0]) * 1024
        cgroups = Path("/proc/self/cgroup").read_text().splitlines()
        for line in cgroups:
            if line.startswith("0::"):
                cap, avail = cgroup_limits("/sys/fs/cgroup", line[3:])
                for k, value in (
                    ("host_total_bytes", cap),
                    ("host_available_bytes", avail),
                ):
                    if value is not None:
                        result[k] = (
                            min(value, result[k]) if result[k] is not None else value
                        )
    except (OSError, ValueError):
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


def available_after_reservations(resources, instances, usage, anonymous=None):
    result = dict(resources)
    reserved = 0
    host_reserved = 0
    if anonymous is None:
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
    # On an integrated GPU, its unallocated promises will draw from system RAM too.
    if result.get("unified_memory"):
        host_reserved += reserved * 1024**2
    if result.get("free_mib") is not None:
        result["free_balance_mib"] = result["free_mib"] - reserved
        result["free_mib"] = max(0, result["free_balance_mib"])
    if result.get("host_available_bytes") is not None:
        result["host_balance_bytes"] = result["host_available_bytes"] - host_reserved
        result["host_available_bytes"] = max(0, result["host_balance_bytes"])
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
    if resources.get("unified_memory") and not profile.get("cpu_only"):
        host_required = (host_required or 0) + required * 1024**2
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
        if host_required + HOST_RESERVE_BYTES > available:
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
