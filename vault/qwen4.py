"""Validate the Qwen4 build-specific launcher settings."""

import re
from profiles import validate

QWEN4_MODELS = ("qwen4-35b-iq2-xs", "qwen4-35b-iq3-s")
QWEN4_ENGINE = "b12987-qwen4"


def qwen4_command(binary, weights, identity, profile, port):
    """Replay benchmark arguments while keeping the model, bind and slot sizes managed."""
    if (
        identity not in QWEN4_MODELS
        or profile.get("model") != identity
        or profile.get("engine") != QWEN4_ENGINE
    ):
        raise ValueError(
            "Qwen4 requires a measured profile for the selected quant and runtime"
        )
    validate(profile)
    if profile.get("id") == "custom" or not profile.get("gpu_required_mib"):
        raise ValueError("Select an exact measured Qwen4 profile")
    if type(port) is not int or not 1024 <= port <= 65535:
        raise ValueError("Invalid local port")
    flags = profile.get("qwen4_args")
    if (
        not isinstance(flags, list)
        or not flags
        or not all(isinstance(x, str) for x in flags)
    ):
        raise ValueError("Missing measured Qwen4 settings")
    toggles = {
        "--no-warmup",
        "--jinja",
        "--no-mmap",
        "--mlock",
        "--metrics",
        "--slots",
        "--no-context-shift",
        "--kv-unified",
        "--no-kv-offload",
        "--no-op-offload",
    }
    options = {
        "-ngl": r"(?:[0-9]{1,3}|all|auto)",
        "-ncmoe": r"[0-9]{1,3}",
        "-fa": "on|off|auto",
        "--fit": "on|off",
        "-ctk": "f16|q8_0|q4_0|q5_0|q5_1|iq4_nl",
        "-ctv": "f16|q8_0|q4_0|q5_0|q5_1|iq4_nl",
        "--threads": r"[1-9][0-9]?",
        "-b": r"[1-9][0-9]{0,4}",
        "-ub": r"[1-9][0-9]{0,4}",
        "--reasoning": "off|on|auto",
        "--reasoning-budget": r"[0-9]{1,5}",
        "--spec-type": r"[a-z][a-z0-9_-]*(?:,[a-z][a-z0-9_-]*)*",
        "--ctx-checkpoints": r"[0-9]{1,2}",
        "--cache-ram": r"[0-9]{1,5}",
        "--spec-draft-n-max": r"[1-9][0-9]?",
        "--spec-draft-n-min": r"[0-9]{1,2}",
        "--threads-batch": r"[1-9][0-9]?",
        "--load-mode": "auto|none|mmap|direct",
        "-ot": r"[A-Za-z0-9_.\\*+?(){}|^\[\]$,-]+=(?:CPU|CUDA0)",
    }
    aliases = {
        "--n-gpu-layers": "-ngl",
        "--gpu-layers": "-ngl",
        "--n-cpu-moe": "-ncmoe",
        "--flash-attn": "-fa",
        "--cache-type-k": "-ctk",
        "--cache-type-v": "-ctv",
        "--batch-size": "-b",
        "--ubatch-size": "-ub",
        "-t": "--threads",
        "-tb": "--threads-batch",
        "--override-tensor": "-ot",
    }
    index = 0
    while index < len(flags):
        flag = aliases.get(flags[index], flags[index])
        index += 1
        if flag in toggles:
            continue
        if (
            flag not in options
            or index == len(flags)
            or not re.fullmatch(options[flag], flags[index])
        ):
            raise ValueError("Unrecognized Qwen4 benchmark setting: " + flag)
        index += 1
    # The Vault toolbar reads the local /metrics endpoint for live token counters.
    metrics = [] if "--metrics" in flags else ["--metrics"]
    return [
        str(binary),
        "--model",
        str(weights),
        "--alias",
        identity,
        "--host",
        "127.0.0.1",
        "--port",
        str(port),
        "--ctx-size",
        str(profile["context"] * profile["sessions"]),
        "--parallel",
        str(profile["sessions"]),
        *metrics,
        *flags,
    ]
