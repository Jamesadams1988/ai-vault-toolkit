"""Qwen4 text packs served by Strata Terminal and its strata-q4-lite engine."""

import hashlib
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys

from atomic_files import replacement_path, write_json
from library import STATE
from storage import bundle_directory

PACK = re.compile(r"Qwen4-35B-A3B-(Compact|Balanced|Ultra)\.strata$", re.I)
GIB = 1024**3
HIP_RESIDENT_GIB = {"compact": 13, "balanced": 22, "ultra": 29}


def discovery_fit(row, hardware):
    """Estimate initial placement using upstream qwen4_fit.py and Vault's reserve."""
    name = Path(row.get("filename") or row.get("model") or row.get("path") or "").name
    match = PACK.fullmatch(name)
    backend = hardware.get("backend")
    free = hardware.get("allocatable_mib", hardware.get("free_mib"))
    ram = hardware.get("host_allocatable_bytes", hardware.get("host_available_bytes"))
    unavailable = dict(
        fits=False, placement="unavailable", fit_label="Strata unavailable"
    )
    if not match or sys.platform != "linux" or backend not in ("nvidia", "amd"):
        return dict(
            unavailable,
            reason="These Qwen4 packs use the Strata CUDA or HIP engine on Linux.",
        )
    if free is None or ram is None:
        return dict(
            unavailable,
            reason="Available graphics and host memory are required to estimate this pack.",
        )
    usable = (free - hardware.get("reserve_mib", 4096)) / 1024
    tier = match[1].lower()
    floor = HIP_RESIDENT_GIB[tier] if backend == "amd" else 6
    if usable < floor or ram < 3 * GIB:
        return dict(
            unavailable,
            reason=(
                f"This pack needs about {floor * GIB / 10**9:.1f} GB of GPU memory "
                f"after the reserve and {3 * GIB / 10**9:.1f} GB of available RAM."
            ),
        )
    # q4lite maps the PLE table from disk. Experts exceeding the GPU cache
    # spill to pinned RAM, leaving about 10.7 GB for the OS, then read from the pack.
    required = (row.get("size") or row.get("weight_bytes") or 0) / GIB + 2
    if required <= 2:
        required = HIP_RESIDENT_GIB[tier]
    spill = max(0, required - usable)
    if hardware.get("unified_memory"):
        pool = min(usable, ram / GIB - 2)
        if pool < floor:
            return dict(
                unavailable,
                reason="The shared memory pool has insufficient available space after reserves.",
            )
        spill = max(0, required - pool)
        host_cache = 0
    else:
        host_cache = max(0, ram / GIB - 10)
    if spill > host_cache:
        mode, label = "disk", "GPU + RAM + disk"
    elif spill > 0:
        mode, label = "hybrid", "GPU + RAM"
    else:
        mode, label = "gpu", "GPU with mapped PLE table"
    if backend == "amd" and mode == "disk":
        return dict(
            unavailable,
            reason="Disk expert streaming for this tier is qualified on NVIDIA. HIP needs resident capacity.",
        )
    return dict(
        fits=True,
        placement=mode,
        fit_label=label,
        reason=f"Estimated {tier} placement: {label}. Strata maps the PLE table from local storage. SSD storage is recommended.",
    )


def installation():
    cli = shutil.which(os.environ.get("AI_VAULT_STRATA", "strata"))
    if not cli:
        return None, None, None, None
    root = Path(cli).resolve().parent
    terminal = next(
        (
            d
            for d in (root, root.parent, root.parent / "terminal")
            if (d / "tools/strata_tokenizer.py").is_file()
        ),
        None,
    )
    if os.environ.get("AI_VAULT_STRATA_DIR"):
        terminal = Path(os.environ["AI_VAULT_STRATA_DIR"]).expanduser()
        if not (terminal / "tools/strata_tokenizer.py").is_file():
            terminal = None
    data = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
    components = Path(
        os.environ.get("STRATA_COMPONENTS_DIR", data / "strata/components")
    )
    engine = shutil.which(os.environ.get("AI_VAULT_STRATA_ENGINE", "strata-q4-lite"))
    if not engine and not os.environ.get("AI_VAULT_STRATA_ENGINE"):
        # Let Strata resolve the active backend/version from the installed component.
        if any((components / "shapes/q4_lite").glob("**/strata-q4-lite")):
            engine = "component:strata-q4-lite/strata-q4-lite"
    python = os.environ.get("STRATA_PYTHON") or next(
        (
            str(p)
            for p in (root.parent / "python/bin/python3", root / "python/bin/python3")
            if p.is_file()
        ),
        sys.executable,
    )
    return cli, engine, terminal, python


def serve_command(model, profile, port):
    cli, engine, terminal, python = installation()
    if not all((cli, engine, terminal, python)):
        raise ValueError(
            "Install Strata Terminal and its Qwen4 engine, or configure AI_VAULT_STRATA_DIR and AI_VAULT_STRATA_ENGINE."
        )
    weights = bundle_directory(model) / Path(model["model"]).name
    ple = weights.with_name("Qwen4-35B-A3B-PLE-Q4.gguf")
    raw = weights.parent / "tokenizer"
    if not ple.is_file() or not (raw / "tokenizer.json").is_file():
        raise ValueError(
            "The Strata text pack requires its PLE-Q4 table and tokenizer."
        )
    token = hashlib.sha256(str(weights).encode()).hexdigest()[:16]
    folder = STATE / "strata" / token / profile["asset_signature"]
    tokenizer = folder / "tokenizer"
    if not (tokenizer / "chat_template.jinja").is_file():
        subprocess.run(
            [
                python,
                "-I",
                "-c",
                "import sys;sys.path.insert(0,sys.argv[1]);from strata_tokenizer import extract_hf;"
                "extract_hf(sys.argv[2],sys.argv[3],pre='qwen35')",
                str(terminal / "tools"),
                str(raw),
                str(folder),
            ],
            check=True,
            timeout=45,
        )
    if str(engine).startswith("component:"):
        # Upstream resolves the installed backend and verifies its signed files.
        found = subprocess.run(
            [
                python,
                "-I",
                "-c",
                "import sys; sys.path.insert(0,sys.argv[1]); from strata_control.engine_component import expand; "
                "print(expand(sys.argv[2],{'backend':sys.argv[3]}))",
                str(terminal),
                engine,
                profile["strata_backend"],
            ],
            capture_output=True,
            text=True,
            timeout=60,
        )
        if found.returncode:
            raise ValueError(
                "Strata could not resolve the installed Qwen4 component: "
                + found.stderr[-400:]
            )
        engine = found.stdout.strip()
    if not Path(engine).is_file():
        raise ValueError("The selected Strata component is missing")
    # The 0.2.27 Terminal strips --ram-budget-mib from its engine argument list.
    # Supply that native Q4 option only on the serving path. Keep --info/--version
    # probes intact. The basename identifies the Q4 protocol to Terminal.
    wrapper = folder / profile["id"] / "strata-q4-lite"
    with replacement_path(wrapper) as temp:
        temp.write_text(
            '#!/bin/sh\nfor arg do\n  if [ "$arg" = --serve ]; then\n'
            f'    set -- "$@" --ram-budget-mib {int(profile["resident_mib"])}\n'
            "    break\n  fi\ndone\nexec " + shlex.quote(str(engine)) + ' "$@"\n'
        )
        temp.chmod(0o700)
    args = [
        "--model",
        str(weights),
        "--ple-gguf",
        str(ple),
        "--max-ctx",
        str(profile["context"]),
        "--vram-reserve",
        str(profile["reserve_mib"]),
        "--chunk",
        str(profile["batch"]),
    ]
    config = folder / (profile["id"] + ".json")
    write_json(
        config,
        dict(
            exe=str(wrapper),
            args=args,
            cwd=str(folder),
            tokenizer=str(tokenizer),
            model_name=profile["api_model"],
            arch="qwen4exp_q4_lite",
            open_browser=False,
            host="127.0.0.1",
            backend=profile["strata_backend"],
            thinking="off",
            lib_dirs=[str(Path(engine).parent)],
        ),
    )
    return [
        cli,
        "serve",
        "--profile",
        str(config),
        "--host",
        "127.0.0.1",
        "--port",
        str(port),
        "--offline",
    ]
