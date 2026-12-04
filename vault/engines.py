"""Build loopback-only engine arguments from catalog assets and runtime paths."""

import os
from pathlib import Path
import shutil

from atomic_files import write_json
from library import BASE, DATA, ROOT, STATE, read
from profiles import llama_command
from qwen4 import QWEN4_MODELS, qwen4_command

HARNESSES = {
    "llama": ("llama.cpp · Chat + API", 8088),
    "comfy": ("ComfyUI · Image / video / audio", 8188),
    "speech": ("Chatterbox · Speech UI", 7868),
    "northcua": ("NorthCUA · Vision endpoint", 8084),
    "llama-inkling": ("NInfer · Inkling text API", 8104),
}


def binary(setting, fallback=None):
    value = os.environ.get(setting) or fallback
    if value:
        return shutil.which(str(Path(value).expanduser()))
    return None


def comfy_dir():
    return (
        Path(os.environ.get("AI_VAULT_COMFY_DIR", ROOT / "runtime/ComfyUI"))
        .expanduser()
        .resolve()
    )


def speech_python():
    return binary("AI_VAULT_SPEECH_PYTHON", ROOT / "runtime/speech-venv/bin/python")


def inkling_weights():
    return (
        Path(
            os.environ.get(
                "AI_VAULT_INKLING_WEIGHTS", ROOT / "runtime/inkling/model.ninfer"
            )
        )
        .expanduser()
        .resolve()
    )


def installed(harness, model=None):
    if harness in ("llama", "northcua"):
        key = (
            "AI_VAULT_QWEN4_SERVER"
            if model in QWEN4_MODELS
            else "AI_VAULT_LLAMA_SERVER"
        )
        return bool(
            binary(key, os.environ.get("AI_VAULT_LLAMA_SERVER", "llama-server"))
        )
    if harness == "comfy":
        return (comfy_dir() / "main.py").is_file() and bool(
            binary("AI_VAULT_COMFY_PYTHON", "python3")
        )
    if harness == "speech":
        return bool(speech_python())
    if harness == "llama-inkling":
        return (
            bool(binary("AI_VAULT_NINFER_SERVER", "ninfer-serve"))
            and inkling_weights().is_file()
        )
    return False


def prepare_comfy():
    paths = STATE / "comfy/models"
    paths.mkdir(parents=True, exist_ok=True)
    groups = set()
    for name, source in read(DATA / "comfy-assets.json").items():
        groups.add(name.split("/")[0])
        target = paths / name
        target.parent.mkdir(exist_ok=True)
        if not target.is_symlink() and not target.exists():
            try:
                target.symlink_to(ROOT / source)
            except FileExistsError:
                pass
        if target.resolve() != (ROOT / source).resolve():
            raise ValueError("Comfy model alias is occupied: " + name)
    config = STATE / "comfy/extra-model-paths.json"
    write_json(
        config, {"vault": {"base_path": str(paths), **{g: g for g in sorted(groups)}}}
    )
    return config


def command(model, harness, profile, port):
    if not installed(harness, model["id"]):
        raise ValueError(
            "Install the selected engine and configure its path as described in vault/README.md"
        )
    identity = model["id"]
    if harness == "llama":
        weights = ROOT / model["model"]
        if identity in QWEN4_MODELS:
            executable = binary(
                "AI_VAULT_QWEN4_SERVER",
                os.environ.get("AI_VAULT_LLAMA_SERVER", "llama-server"),
            )
            return qwen4_command(executable, weights, identity, profile, port)
        return llama_command(
            binary("AI_VAULT_LLAMA_SERVER", "llama-server"),
            weights,
            identity,
            profile,
            port,
        )
    if harness == "northcua":
        weights, projection = model["required"]
        if profile["sessions"] != 1:
            raise ValueError("NorthCUA requires one session")
        return [
            binary("AI_VAULT_LLAMA_SERVER", "llama-server"),
            "-m",
            str(ROOT / weights),
            "--mmproj",
            str(ROOT / projection),
            "--host",
            "127.0.0.1",
            "--port",
            str(port),
            "--alias",
            identity,
            "--ctx-size",
            str(profile["context"]),
            "--parallel",
            "1",
            "--batch-size",
            "256",
            "--ubatch-size",
            "128",
            "--n-gpu-layers",
            "99",
            "--cache-type-k",
            "f16",
            "--cache-type-v",
            "f16",
            "--metrics",
        ]
    if harness == "llama-inkling":
        if (profile.get("engine"), profile["context"], profile["sessions"]) != (
            "ninfer-iq2-dspark",
            262144,
            1,
        ):
            raise ValueError("NInfer requires the native Inkling 256K profile")
        return [
            binary("AI_VAULT_NINFER_SERVER", "ninfer-serve"),
            str(inkling_weights()),
            "--host",
            "127.0.0.1",
            "--port",
            str(port),
            "--model-id",
            identity,
            "--max-context",
            "262144",
            "--kv-capacity",
            "262144",
            "--max-concurrency",
            "1",
            "--prefill-chunk",
            "512",
            "--kv-dtype",
            "rk4v4",
            "--spec",
            "dspark",
            "--draft-tokens",
            "3",
            "--adaptive-mtp",
            "--host-cache-mib",
            "16384",
        ]
    if harness == "comfy":
        config = prepare_comfy()
        return [
            binary("AI_VAULT_COMFY_PYTHON", "python3"),
            str(BASE / "comfy_server.py"),
            "--listen",
            "127.0.0.1",
            "--port",
            str(port),
            "--disable-auto-launch",
            "--disable-api-nodes",
            "--preview-method",
            "none",
            "--cache-none",
            "--reserve-vram",
            "4",
            "--disable-dynamic-vram",
            "--disable-smart-memory",
            "--extra-model-paths-config",
            str(config),
            "--output-directory",
            str(ROOT / "outputs"),
        ]
    return [speech_python(), str(BASE / "speech_ui.py")]
