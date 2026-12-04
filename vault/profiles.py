"""Validated inference presets; context always means tokens per independent session."""

import math

CACHE_TYPES = ("f16", "q8_0", "q4_0", "q5_0", "q5_1", "iq4_nl")
MAX_SESSIONS = 128
MAX_NATIVE_CONTEXT = 262144
MAX_EXTENDED_CONTEXT = 1010000


def validate(profile):
    context = profile.get("context", 32768)
    sessions = profile.get("sessions", 1)
    if type(context) is not int or not 1024 <= context <= MAX_EXTENDED_CONTEXT:
        raise ValueError("Context is outside supported model limits")
    scaling = profile.get("rope_scaling")
    if context > MAX_NATIVE_CONTEXT or scaling is not None:
        factor = profile.get("rope_scale")
        if (
            scaling != "yarn"
            or factor not in (2, 4)
            or profile.get("yarn_orig_ctx") != MAX_NATIVE_CONTEXT
            or profile.get("rope_freq_base") != 10000000
        ):
            raise ValueError(
                "Extended context requires explicit supported YaRN settings"
            )
        if context > MAX_NATIVE_CONTEXT * factor:
            raise ValueError("Context exceeds configured YaRN factor")
    if type(sessions) is not int or not 1 <= sessions <= MAX_SESSIONS:
        raise ValueError(f"Sessions must be between 1 and {MAX_SESSIONS}")
    for key in ("cache", "cache_k", "cache_v"):
        if profile.get(key, profile.get("cache", "q8_0")) not in CACHE_TYPES:
            raise ValueError("Unsupported KV cache type")
    for key in ("gpu_layers", "cpu_moe_layers", "cpu_ffn_layers"):
        value = profile.get(key, 99 if key == "gpu_layers" else 0)
        if type(value) is not int or not 0 <= value <= 999:
            raise ValueError("Invalid layer offload count")
    for key, low, high in [
        ("batch", 32, 4096),
        ("ubatch", 16, 1024),
        ("threads", 1, 64),
        ("checkpoints", 0, 32),
        ("host_cache_mib", 0, 32768),
    ]:
        if key in profile and (
            type(profile[key]) is not int or not low <= profile[key] <= high
        ):
            raise ValueError("Invalid " + key)
    if "no_kv_offload" in profile and type(profile["no_kv_offload"]) is not bool:
        raise ValueError("Host KV cache selection must be a boolean")
    if profile.get("cpu_moe_layers") and profile.get("cpu_ffn_layers"):
        raise ValueError("Choose dense FFN or MoE offload, not both")
    if "gpu_required_mib" in profile and (
        type(profile["gpu_required_mib"]) not in (int, float)
        or not math.isfinite(profile["gpu_required_mib"])
        or profile["gpu_required_mib"] < 0
    ):
        raise ValueError("Invalid measured VRAM requirement")
    if "host_required_bytes" in profile and (
        type(profile["host_required_bytes"]) is not int
        or profile["host_required_bytes"] < 0
    ):
        raise ValueError("Invalid measured host RAM requirement")
    if "cpu_only" in profile:
        if type(profile["cpu_only"]) is not bool:
            raise ValueError("CPU-only selection must be a boolean")
        if profile["cpu_only"] and (
            profile.get("gpu_layers") != 0
            or profile.get("gpu_required_mib") != 0
            or not profile.get("no_kv_offload")
            or not profile.get("no_op_offload")
            or not profile.get("host_required_bytes")
        ):
            raise ValueError(
                "CPU-only profiles require zero GPU budget, host RAM admission and disabled GPU offload"
            )
    if profile.get("reasoning", "off") not in ("off", "on", "auto"):
        raise ValueError("Invalid reasoning mode")
    return dict(profile, context=context, sessions=sessions)


def llama_command(binary, weights, alias, profile, port):
    p = validate(profile)
    if type(port) is not int or not 1024 <= port <= 65535:
        raise ValueError("Invalid local port")
    c = [
        str(binary),
        "--model",
        str(weights),
        "--alias",
        alias,
        "--host",
        "127.0.0.1",
        "--port",
        str(port),
        "--ctx-size",
        str(p["context"] * p["sessions"]),
        "--kv-unified-per-slot",
        str(p["context"]),
        "--parallel",
        str(p["sessions"]),
        "--kv-unified",
        "--n-gpu-layers",
        str(p.get("gpu_layers", 99)),
        "--flash-attn",
        "on",
        "--cache-type-k",
        p.get("cache_k", p.get("cache", "q8_0")),
        "--cache-type-v",
        p.get("cache_v", p.get("cache", "q8_0")),
        "--batch-size",
        str(p.get("batch", 512)),
        "--ubatch-size",
        str(p.get("ubatch", 128)),
        "--threads",
        str(p.get("threads", 8)),
        "--jinja",
        "--fit",
        "off",
        "--cache-ram",
        str(p.get("host_cache_mib", 0)),
        "--ctx-checkpoints",
        str(p.get("checkpoints", 0)),
        "--reasoning",
        p.get("reasoning", "off"),
        "--metrics",
        "--slots",
        "--no-context-shift",
        "--temp",
        "0.7",
        "--top-p",
        "0.8",
        "--top-k",
        "20",
        "--min-p",
        "0.0",
    ]
    if p.get("reasoning", "off") == "off":
        c += ["--reasoning-budget", "0"]
    if p.get("cpu_moe_layers"):
        c += ["--n-cpu-moe", str(p["cpu_moe_layers"])]
    if p.get("cpu_ffn_layers"):
        c += ["--n-cpu-ffn", str(p["cpu_ffn_layers"])]
    if p.get("no_op_offload"):
        c += ["--no-op-offload"]
    if p.get("no_kv_offload"):
        c += ["--no-kv-offload"]
    if p.get("cpu_only"):
        c += ["--device", "none"]
    if p.get("no_mmap"):
        c += ["--load-mode", "none"]
    if p.get("rope_scaling") == "yarn":
        c += [
            "--rope-scaling",
            "yarn",
            "--rope-scale",
            str(p["rope_scale"]),
            "--yarn-orig-ctx",
            str(p["yarn_orig_ctx"]),
            "--rope-freq-base",
            str(p["rope_freq_base"]),
        ]
    return c


def evidence(result):
    if result.get("status") != "passed":
        return (
            "capacity-tested" if result.get("capacity", {}).get("passed") else "failed"
        )
    if result.get("long", {}).get("passed"):
        return "full-context"
    if result.get("short", {}).get("passed"):
        return "short-prompt"
    return "allocation-only"


def cache_description(profile):
    key = profile.get("cache_k", profile.get("cache", "q8_0")).upper()
    value = profile.get("cache_v", profile.get("cache", "q8_0")).upper()
    description = key + " KV" if key == value else key + " K / " + value + " V"
    return description + " · host RAM" if profile.get("no_kv_offload") else description


def capacity_result(result):
    profile = result.get("profile", {})
    context = profile.get("context", 0)
    sessions = profile.get("sessions", 0)
    requests = result.get("long", {}).get("requests", [])
    slots = result.get("slots", [])
    resources = result.get("resources", {})
    completed = 0
    for request in requests:
        timings = request.get("timings", {})
        processed = timings.get("prompt_n", 0) + timings.get("cache_n", 0)
        full_prompt = request.get("prompt_tokens", 0) >= context - 256
        output = timings.get("predicted_n", 0) > 0
        if (
            full_prompt
            and processed >= request.get("prompt_tokens", 0)
            and output
            and request.get("truncated") is False
        ):
            completed += 1
    allocated = len(slots) == sessions and all(
        slot.get("n_ctx", 0) >= context for slot in slots
    )
    simultaneous = resources.get("peak_active_slots", 0) >= sessions
    passed = bool(
        sessions
        and completed == sessions
        and allocated
        and simultaneous
        and not resources.get("guard_error")
    )
    return dict(
        passed=passed,
        sessions=sessions,
        context=context,
        requests_completed=completed,
        retrieval_correct=sum(bool(request.get("passed")) for request in requests),
        retrieval_total=len(requests),
    )


def evidence_description(profile):
    if profile.get("evidence") == "capacity-tested":
        return f"Requests {profile.get('requests_completed', 0)}/{profile['sessions']} · retrieval {profile.get('retrieval_correct', 0)}/{profile.get('retrieval_total', 0)}"
    if profile.get("coding_harness"):
        return str(profile["sessions"]) + " coding sessions passed"
    labels = {
        "full-context": "Full context verified",
        "short-prompt": "Short prompt tested",
        "coding-tools": "Coding task passed",
        "browser-actions": "Browser task passed",
        "generated": "Generation tested",
    }
    return labels.get(profile.get("evidence"), "Unmeasured")
