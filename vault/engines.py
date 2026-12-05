"""Build loopback-only engine arguments from catalog assets and runtime paths."""

import hashlib
import json
import os
from pathlib import Path
import shutil

from atomic_files import write_json
from library import BASE, DATA, ROOT, STATE, asset_path, read
from profiles import llama_command
from qwen4 import QWEN4_MODELS, qwen4_command

HARNESSES = {
    "ollama": ("Ollama · Local API", 11444),
    "strata": ("Strata · Tiered inference", 8095),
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


# Layouts shipped with Vault releases. Bind libraries to the selected archive.
LLAMA_BUILDS = {
    "general": "llama-b12327",
    "inkling": "b12633/llama-b12633",
    "qwen4": "b12987-qwen4/llama-b12987",
}


def llama_roots():
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    return tuple(
        dict.fromkeys(
            (
                ROOT / "runtime/llama",
                data / "ai-vault-toolkit/runtime/llama",
                data / "ai-vault/runtime/llama",
            )
        )
    )


def llama_server(model=None):
    identity = model.get("id") if isinstance(model, dict) else model
    arch = (model.get("architecture") or "").lower() if isinstance(model, dict) else ""
    qwen4 = identity in QWEN4_MODELS or arch.startswith("qwen4")
    setting = (
        "AI_VAULT_QWEN4_SERVER"
        if qwen4 and os.environ.get("AI_VAULT_QWEN4_SERVER")
        else "AI_VAULT_LLAMA_SERVER"
    )
    server = binary(setting, "llama-server")
    if server or os.environ.get(setting):
        return server
    if qwen4:
        builds = ["qwen4"]
    elif identity == "inkling2-mini-uncensored" or arch.startswith("inkling"):
        builds = ["inkling", "qwen4"]
    else:
        builds = ["general", "inkling", "qwen4"]
    for key in builds:
        for directory in llama_roots():
            server = directory / LLAMA_BUILDS[key] / "llama-server"
            if server.is_file() and os.access(server, os.X_OK):
                return str(server)
    return None


def llama_library_path(executable, inherited=""):
    if not executable:
        return inherited
    folder = Path(executable).resolve().parent
    roots = llama_roots()
    if not any(
        folder == (r / b).resolve() for r in roots for b in LLAMA_BUILDS.values()
    ):
        return inherited
    directories = [str(folder)]
    cuda = folder.parent / ("cudart-" + folder.name + "-bin-ubuntu-cuda-12.8-x64")
    if (folder / "libggml-cuda.so").is_file() and (cuda / "libcudart.so.12").is_file():
        directories.append(str(cuda))
    # Preserve custom system dependencies. Libraries from another Vault build
    # can share the same SONAME with an incompatible ABI.
    for entry in inherited.split(os.pathsep):
        if entry and not any(
            Path(entry).resolve().is_relative_to(r.resolve()) for r in roots
        ):
            directories.append(entry)
    return os.pathsep.join(dict.fromkeys(directories))


def runtime_path(relative):
    data = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    primary = ROOT / "runtime" / relative
    installed_path = data / "ai-vault/runtime" / relative
    return primary if primary.exists() or not installed_path.exists() else installed_path


def comfy_dir():
    return Path(os.environ.get("AI_VAULT_COMFY_DIR") or runtime_path("ComfyUI")).expanduser().resolve()


def comfy_python():
    preferred = runtime_path("comfy-venv/bin/python")
    return binary("AI_VAULT_COMFY_PYTHON", preferred if preferred.is_file() else "python3")


def speech_python():
    return binary("AI_VAULT_SPEECH_PYTHON", runtime_path("speech-venv/bin/python"))


def inkling_server():
    candidate = binary("AI_VAULT_NINFER_SERVER", "ninfer-serve")
    if not candidate and not os.environ.get("AI_VAULT_NINFER_SERVER"):
        candidate = binary("AI_VAULT_NINFER_SERVER", ROOT / "runtime/inkling/ninfer-serve")
    return str(Path(candidate).resolve()) if candidate else None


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
    if harness == "ollama":
        return bool(binary("AI_VAULT_OLLAMA", "ollama"))
    if harness == "strata":
        from strata_runtime import installation

        return all(installation())
    if harness in ("llama", "northcua"):
        return bool(llama_server(model))
    if harness == "comfy":
        return (comfy_dir() / "main.py").is_file() and bool(
            comfy_python()
        )
    if harness == "speech":
        return bool(speech_python())
    if harness == "llama-inkling":
        return (
            bool(inkling_server())
            and inkling_weights().is_file()
        )
    return False


def prepare_comfy():
    sources = {name: asset_path(source) for name, source in read(DATA / "comfy-assets.json").items()}
    mapping = hashlib.sha256(json.dumps({n: str(s) for n, s in sources.items()}, sort_keys=True).encode()).hexdigest()[:20]
    paths = STATE / "comfy" / mapping / "models"
    paths.mkdir(parents=True, exist_ok=True)
    groups = set()
    for name, source in sources.items():
        groups.add(name.split("/")[0])
        target = paths / name
        target.parent.mkdir(exist_ok=True)
        if not target.is_symlink() and not target.exists():
            try:
                target.symlink_to(source)
            except FileExistsError:
                pass
        if target.resolve() != source.resolve():
            raise ValueError("Comfy model alias is occupied: " + name)
    config = paths.parent / "extra-model-paths.json"
    write_json(
        config, {"vault": {"base_path": str(paths), **{g: g for g in sorted(groups)}}}
    )
    return config


def command(model, harness, profile, port):
    if not installed(harness, model):
        raise ValueError(
            "Install the selected engine and configure its path as described in vault/README.md"
        )
    identity = model["id"]
    if harness == "ollama":
        return [binary("AI_VAULT_OLLAMA", "ollama"), "serve"]
    if harness == "strata":
        from strata_runtime import serve_command

        return serve_command(model, profile, port)
    if harness == "llama" and profile.get("recipe_engine"):
        server = llama_server(model)
        args = [
            server,
            "--model",
            str(asset_path(model["model"])),
            "--alias",
            identity,
            "--host",
            "127.0.0.1",
            "--port",
            str(port),
            "--ctx-size",
            str(profile["context"] * profile.get("sessions", 1)),
            "--parallel",
            str(profile.get("sessions", 1)),
            "--slots",
            "--threads",
            str(profile["threads"]),
            "--batch-size",
            str(profile["batch"]),
            "--ubatch-size",
            str(profile["batch"]),
            "--metrics",
        ]
        if profile.get("cpu_only"):
            args.extend(
                [
                    "--device",
                    "none",
                    "--n-gpu-layers",
                    "0",
                    "--no-kv-offload",
                    "--no-op-offload",
                ]
            )
        else:
            args.extend(["--fit", "on", "--fit-target", str(profile["reserve_mib"])])
        if profile.get("adapter_path"):
            args.extend(["--lora", str(asset_path(profile["adapter_path"]))])
        return args
    if harness == "llama":
        weights = asset_path(model["model"])
        if identity in QWEN4_MODELS:
            executable = llama_server(model)
            return qwen4_command(executable, weights, identity, profile, port)
        return llama_command(
            llama_server(model),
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
            llama_server(model),
            "-m",
            str(asset_path(weights)),
            "--mmproj",
            str(asset_path(projection)),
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
            str(profile.get("gpu_layers", 99)),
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
            inkling_server(),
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
            comfy_python(),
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
            str(profile.get("reserve_mib", 4096) / 1024),
            *([profile["comfy_mode"]] if profile.get("comfy_mode") else []),
            "--disable-dynamic-vram",
            "--disable-smart-memory",
            "--extra-model-paths-config",
            str(config),
            *(
                [
                    "--input-directory",
                    profile["trial_input"],
                    "--user-directory",
                    profile["trial_user"],
                    "--temp-directory",
                    str(Path(profile["trial_user"]).parent / "comfy-temp"),
                ]
                if profile.get("trial_input")
                else []
            ),
            "--output-directory",
            str(profile.get("trial_output") or ROOT / "outputs"),
        ]
    return [speech_python(), str(BASE / "speech_ui.py")]
