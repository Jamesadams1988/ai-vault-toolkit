"""Convert verified PEFT weights using the user's local llama.cpp installation."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from asset_transfer import parent_directory, process_asset
import library
import storage


def converter():
    configured = os.environ.get("AI_VAULT_LORA_CONVERTER")
    candidate = (
        Path(configured).expanduser()
        if configured
        else (
            shutil.which("convert_lora_to_gguf.py")
            or library.ROOT / "runtime/llama.cpp/convert_lora_to_gguf.py"
        )
    )
    script = Path(candidate).resolve()
    if not script.is_file() or any(
        script.is_relative_to(r / d) for r in storage.managed_roots() for d in ("models", "adapters")
    ) or any(script.is_relative_to(e["path"]) for e in storage.config().get("libraries", [])):
        return None
    return script


def convert(weight_path, adapter_config, base_config, read_metadata):
    script = converter()
    if not script:
        raise ValueError("Set AI_VAULT_LORA_CONVERTER to llama.cpp's local convert_lora_to_gguf.py.")
    python = os.environ.get("AI_VAULT_LORA_PYTHON", sys.executable)
    # Isolate the upstream converter's expected filenames. It may fall back to
    # pickle when safetensors are absent. This directory has only verified files.
    library.STATE.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="peft-", dir=library.STATE) as tmp:
        work = Path(tmp)
        adapter = work / "adapter"
        base = work / "base"
        adapter.mkdir()
        base.mkdir()
        (adapter / "adapter_model.safetensors").symlink_to(weight_path)
        (adapter / "adapter_config.json").symlink_to(adapter_config)
        (base / "config.json").symlink_to(base_config)
        output = work / "converted.gguf"
        env = dict(
            os.environ,
            HF_HUB_OFFLINE="1",
            TRANSFORMERS_OFFLINE="1",
            HF_HOME=str(work / "hf"),
            CUDA_VISIBLE_DEVICES="",
            PYTHONDONTWRITEBYTECODE="1",
        )
        args = [
            python,
            "-B",
            str(script),
            "--base",
            str(base),
            "--outtype",
            "f16",
            "--outfile",
            str(output),
            str(adapter),
        ]
        try:
            with (work / "conversion.log").open("wb") as log:
                subprocess.run(
                    args,
                    cwd=work,
                    env=env,
                    stdin=subprocess.DEVNULL,
                    stdout=log,
                    stderr=log,
                    timeout=1800,
                    check=True,
                )
        except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
            raise ValueError(
                "LoRA conversion failed. Check the adapter architecture and AI_VAULT_LORA_PYTHON "
                "with llama.cpp's converter requirements installed."
            ) from error
        if not output.is_file():
            raise ValueError("The local converter did not produce GGUF weights")
        metadata = read_metadata(output)
        if metadata.get("general.type") != "adapter" or metadata.get("adapter.type") != "lora":
            raise ValueError("The converted GGUF is not a LoRA adapter")
        with output.open("rb") as fp:
            asset = dict(
                sha256=hashlib.file_digest(fp, "sha256").hexdigest(), size=os.fstat(fp.fileno()).st_size
            )
        dirs = ["adapters", "converted"]
        name = asset["sha256"] + ".gguf"
        relative = "/".join(dirs + [name])
        with parent_directory(library.download_root(write=True), dirs, create=True) as parent:
            try:
                os.link(output, name, dst_dir_fd=parent)
            except FileExistsError:
                pass
        # Removing the temporary hard link before recording the stat fingerprint
        # keeps the receipt valid after the private conversion directory is removed.
        output.unlink()
        process_asset(library.download_root(write=True), relative, asset, record=library.record_asset(relative, asset))
    return relative, asset
