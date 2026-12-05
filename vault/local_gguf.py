"""Explicitly adopt single-file text models from a connected read-only library."""

import hashlib
import os
from pathlib import Path

import library
import storage
from atomic_files import write_json
from hub import _gguf_fields

TEXT_ARCHITECTURES = {
    "llama",
    "qwen",
    "qwen2",
    "qwen2moe",
    "qwen3",
    "qwen3moe",
    "qwen35",
    "qwen35moe",
    "qwen4",
    "qwen4moe",
    "mistral",
    "mistral3",
    "gemma",
    "gemma2",
    "gemma3",
    "phi2",
    "phi3",
    "phimoe",
    "deepseek",
    "deepseek2",
    "gpt-oss",
    "gptoss",
    "smollm3",
    "granite",
    "granitemoe",
    "inkling2_loop",
}


def inspect_file(path, folder):
    if not path.resolve().is_relative_to(folder) or not path.is_file():
        raise ValueError("Reconnect this model library.")
    with path.open("rb") as fp:
        fields = _gguf_fields(fp, os.fstat(fp.fileno()).st_size, local_import=True)
    arch = fields.get("general.architecture")
    if (
        fields.get("general.type", "model") != "model"
        or arch not in TEXT_ARCHITECTURES
        or fields.get("split.count", 1) != 1
        or not fields.get("has_tokenizer")
        or not fields.get("has_chat_template")
        or fields.get(f"{arch}.pooling_type") is not None
    ):
        raise ValueError("This file is not a supported standalone GGUF chat model.")
    context = fields.get(f"{arch}.context_length")
    if type(context) is not int or not 1024 <= context <= 2**31:
        raise ValueError("The checkpoint does not declare a usable context length.")
    return {"architecture": arch, "native_context": context}


def inspect_entry(entry, folder):
    if (
        entry["format"] != "gguf"
        or len(entry["members"]) != 1
        or entry["library_state"] != "external"
    ):
        return {
            "can_enable": False,
            "enable_reason": "Enabling a local model requires a complete single-file GGUF chat model.",
        }
    path = folder / next(iter(entry["members"]))
    try:
        fields = inspect_file(path, folder)
    except (OSError, ValueError, RuntimeError) as exc:
        return {"can_enable": False, "enable_reason": str(exc)}
    return dict(
        fields,
        can_enable=True,
        enable_reason="Enable this GGUF in place to measure a recipe for this computer.",
    )


def enable(identity):
    cfg = storage.config()
    current = cfg.get("enabled", {}).get(identity)
    if current:
        library.verify(identity)
        return {"model": identity, "message": "This local model is already enabled."}
    match = next(
        (
            (Path(e["path"]), r)
            for e in cfg.get("libraries", [])
            for r in e.get("external", [])
            if r["id"] == identity
        ),
        None,
    )
    if not match:
        raise ValueError("Refresh the connected library and select a discovered model.")
    folder, row = match
    if len(row["members"]) != 1:
        raise ValueError("Select a complete single-file GGUF chat model.")
    relative = next(iter(row["members"]))
    path = folder / relative
    before = library.fingerprint(path.stat())
    check = inspect_entry(row, folder)
    if not check["can_enable"]:
        raise ValueError(check["enable_reason"])
    if before[2] != row["members"][relative]:
        raise ValueError("This file changed. Refresh the library before enabling it.")
    # Hash outside the launch lock. Recheck the open file and directory entry
    # afterwards so a changed path can never inherit this content identity.
    with path.open("rb") as fp:
        if before != library.fingerprint(os.fstat(fp.fileno())):
            raise ValueError("The model changed during verification.")
        pin = hashlib.file_digest(fp, "sha256").hexdigest()
    name = f"models/local/{identity}/weights.gguf"
    asset = {"sha256": pin, "size": before[2]}
    model = {
        "id": identity,
        "name": row["name"],
        "kind": "text",
        "format": "gguf",
        "harnesses": ["llama"],
        "model": name,
        "required": [name],
        "context": min(4096, check["native_context"]),
        "native_context": check["native_context"],
        "max_context": min(262144, check["native_context"]),
        "architecture": check["architecture"],
        "source_library": str(folder),
        "local_import": True,
    }
    with library.lock():
        cfg = dict(storage.config())
        if not path.resolve().is_relative_to(folder) or before != library.fingerprint(
            path.stat()
        ):
            raise ValueError("The model changed during verification.")
        if not any(
            e["path"] == str(folder)
            and any(r["id"] == identity for r in e.get("external", []))
            for e in cfg.get("libraries", [])
        ):
            raise ValueError("The library changed. Refresh and try again.")
        enabled = dict(cfg.get("enabled", {}))
        if identity in enabled and enabled[identity]["asset"]["sha256"] != pin:
            raise ValueError("The enabled model changed during verification.")
        enabled[identity] = {
            "model": model,
            "asset": asset,
            "relative": relative,
            "folder": str(folder),
        }
        write_json(library.receipt_path(name), {"file": before, "sha256": pin})
        write_json(library.STATE / "storage.json", dict(cfg, enabled=enabled))
    return {
        "model": identity,
        "message": "Enabled in place. Auto optimize to measure a launch recipe.",
    }
