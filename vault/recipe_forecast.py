"""Bandwidth-only single-stream estimate for a verified dense GGUF on a discrete GPU."""
from functools import lru_cache
from pathlib import Path

import library
from hub_inspector import bandwidth, roofline


@lru_cache(maxsize=16)
def architecture(path, size, mtime):
    from hub import _gguf_fields
    with path.open("rb") as file:
        metadata = _gguf_fields(file, size, architecture_only=True)
    return metadata.get("general.architecture")


def ceiling(model, device, adapter=None):
    if adapter or model.get("kind") != "text" or not model.get("model","").lower().endswith(".gguf"):
        return {}
    try:
        weights = [name for name in model["required"] if name.endswith(".gguf") and "mmproj" not in Path(name).name.lower()]
        primary = library.asset_path(model["model"])
        info = primary.stat()
        arch = model.get("architecture") or architecture(primary, info.st_size, info.st_mtime_ns)
        size = sum(library.asset_path(name).stat().st_size for name in weights)
        speed = bandwidth(device)
        limit = roofline(arch, size, device, speed)
        if limit:
            return dict(tps=limit, bandwidth_gbs=speed, weight_bytes=size, device=device.get("device_name"))
    except (ValueError, KeyError, OSError):
        pass
    return {}


@lru_cache(maxsize=32)
def kv_bytes_per_token(path, size, mtime):
    """Full-attention dense GGUF, F16 keys and values on every layer."""
    from hub import _gguf_fields
    with path.open("rb") as file:
        meta = _gguf_fields(file, size, attention_only=True)
    arch = meta.get("general.architecture")
    if arch not in {"llama","qwen2","qwen3","mistral","phi3"}:
        return None
    layers = meta.get(f"{arch}.block_count")
    heads = meta.get(f"{arch}.attention.head_count")
    kv = meta.get(f"{arch}.attention.head_count_kv", heads)
    embed = meta.get(f"{arch}.embedding_length")
    if not all(type(n) is int and 1 <= n <= 1_000_000 for n in (layers, heads, kv, embed)):
        return None
    key = meta.get(f"{arch}.attention.key_length", embed // heads)
    value = meta.get(f"{arch}.attention.value_length", embed // heads)
    if not all(type(n) is int and 1 <= n <= 1_000_000 for n in (key, value)):
        return None
    return 2 * layers * kv * (key + value)


def full_gpu_estimate(model, available_mib, context):
    if available_mib is None or not model.get("model") or model.get("format") == "strata":
        return None, ""
    try:
        paths = [library.asset_path(n) for n in model["required"]
                 if n.lower().endswith(".gguf") and "mmproj" not in Path(n).name.lower()]
        if not paths:
            return None, ""
        weights = sum(p.stat().st_size for p in paths)
        available = max(0, available_mib) * 1024**2
        if weights >= available:
            gap = (weights - available) / 1e9
            return None, f"Full weights alone exceed available GPU memory by {gap:.2f} GB. Try CPU or partial offload."
        first = library.asset_path(model["model"])
        info = first.stat()
        kv = kv_bytes_per_token(first, info.st_size, info.st_mtime_ns)
        if not kv:
            return None, f"Full weights leave about {(available - weights)/1e9:.2f} GB for cache and runtime. Cache size is unknown."
        overhead = 512 * 1024**2
        maximum = min(16, max(0, int((available - weights - overhead) // (kv * context))))
        note = f"Full GPU estimate using F16 KV and 0.54 GB runtime overhead. Up to {maximum} of 16 trial slots at this context."
        return (weights + overhead, kv * context, maximum), note
    except (KeyError, ValueError, OSError):
        return None, ""


def suggestions(model, choices, available_mib, host_available_mib, adapter_attached=False):
    """Estimate a shorter context from comparable local trials at fixed concurrency.

    Exclude offload, cache and engine changes from the lines being extrapolated.
    Host reservations must fit both observations. Never admit an estimate for launch.
    """
    if model.get("kind") != "text" or "llama" not in model.get("harnesses", []):
        return []
    context = min(1024, model.get("max_context") or 1024)
    if context < 32:
        return []
    groups = {}
    for choice in choices:
        p = choice["profile"]
        if (choice["engine"] != "llama" or not p.get("context") or not p.get("sessions")
                or p["sessions"] > 16 or p.get("cpu_only")):
            continue
        if choice["preview"].get("limiting_pool") == "host":
            continue
        gpu = p.get("gpu_required_mib")
        if gpu is None or gpu <= 0 or (host_available_mib is None or
                p.get("host_required_bytes", 0) > host_available_mib * 1024**2):
            continue
        setting_keys = ("recipe_engine","sessions","cache","cache_k","cache_v","gpu_layers","cpu_ffn_layers",
                        "cpu_moe_layers","no_kv_offload","no_op_offload","threads","batch","ubatch",
                        "engine","adapter","no_mmap","flash_attn","rope_scaling")
        key = tuple(p.get(k) for k in setting_keys)
        points = groups.setdefault(key, {})
        points[p["context"]] = max(gpu, points.get(p["context"], 0))
    predictions = {}
    for group, points in groups.items():
        if len(points) < 2 or available_mib is None:
            continue
        low, high = sorted(points)[:2]
        if context >= high or points[high] <= points[low]:
            continue
        slope = (points[high] - points[low]) / (high - low)
        base = points[low] - slope * low
        if base <= 0:
            continue
        size = round(base + slope * context)
        if size > available_mib:
            continue
        n = group[1]
        if n not in predictions or predictions[n]["estimate_mib"] > size:
            predictions[n] = dict(sessions=n, context=context, estimate_mib=size, gpu_layers=group[5], cache=group[2],
                                  note=f"Projected from {low} and {high} tokens/session with the same offload and cache.")
    sizing, weight_note = ((None, "The combined adapter memory is unmeasured. Test this workload with the adapter attached.")
                           if adapter_attached else full_gpu_estimate(model, available_mib, context))
    if sizing:
        fixed, per_slot, slots = sizing
        for n in [1, slots]:
            if 1 <= n <= slots and n not in predictions:
                predictions[n] = dict(sessions=n, context=context, estimate_mib=round((fixed + n*per_slot) / 1024**2), note=weight_note)
    picks = []
    if 1 in predictions:
        picks.append(predictions[1])
    if predictions and max(predictions) != 1:
        picks.append(predictions[max(predictions)])
    if not any(p["sessions"] == 1 for p in picks):
        picks.insert(0, dict(sessions=1, context=context, estimate_mib=None,
                             note=weight_note or "Memory unmeasured. Compare automatic GPU offload and CPU settings if offered."))
    if len(picks) == 1:
        picks.append(dict(sessions=2, context=context, estimate_mib=None,
                          note="Concurrent capacity is unmeasured for this context. Test two simultaneous sessions."))
    return picks
