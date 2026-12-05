"""Model libraries can live on removable drives. Controller state stays on the system disk."""

import hashlib
import json
import math
import os
import re
import shutil
import tempfile
from functools import lru_cache
from pathlib import Path

import library
from asset_transfer import remaining_bytes
from atomic_files import write_json


@lru_cache(maxsize=8)
def _read_config(path, timestamp):
    return library.read(path)


def config():
    path = library.STATE / "storage.json"
    try:
        return _read_config(path, path.stat().st_mtime_ns)
    except FileNotFoundError:
        return {}


def download_dir():
    return Path(config().get("download_path") or library.ROOT)


def managed_roots():
    return tuple(
        dict.fromkeys(
            [download_dir(), library.ROOT, *map(Path, config().get("previous", []))]
        )
    )


def write_destination():
    root = download_dir()
    if config().get("download_path") and not root.is_dir():
        raise ValueError(
            "Reconnect the selected download folder or choose another location in Storage."
        )
    return root


def file_path(name):
    for entry in config().get("enabled", {}).values():
        if entry["model"]["model"] == name:
            folder = Path(entry["folder"])
            path = folder / entry["relative"]
            if not path.resolve().is_relative_to(folder):
                raise OSError("The enabled model points outside its connected library.")
            return path
    # A stale partial in the new destination must not hide a complete library copy.
    archives = [
        (Path(e["path"]), e["files"][name])
        for e in config().get("libraries", [])
        if name in e.get("files", {})
    ]
    expected_size = next(
        (info["size"] for _, info in archives if info.get("sha256")), None
    )
    partial = None
    for root, relative in [(r, name) for r in managed_roots()] + [
        (r, a["relative"]) for r, a in archives
    ]:
        path = root / relative
        try:
            if not path.is_file() or not path.resolve().is_relative_to(root):
                continue
            if expected_size is None or path.stat().st_size == expected_size:
                return path
            partial = partial or path
        except (OSError, RuntimeError):
            continue
    if partial:
        return partial
    root = download_dir()
    target = root / name
    if not target.resolve().is_relative_to(root):
        raise OSError("A model file points outside its configured library")
    return target


def bundle_directory(model):
    """Expose a directory-based engine's verified components as one logical bundle."""
    required = [Path(n) for n in model["required"]]
    relative_root = Path(os.path.commonpath([p.parent for p in required]))
    members = {p.relative_to(relative_root): file_path(str(p)) for p in required}
    first, source = next(iter(members.items()))
    root = source.parents[len(first.parts) - 1]
    if all(root / rel == path for rel, path in members.items()):
        return root
    layout = sorted((str(k), str(v)) for k, v in members.items())
    identity = hashlib.sha256(json.dumps(layout).encode()).hexdigest()
    root = library.STATE / "bundles" / identity
    for relative, path in members.items():
        link = root / relative
        link.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        try:
            link.symlink_to(path)
        except FileExistsError:
            if not link.is_symlink() or link.resolve() != path.resolve():
                raise ValueError(
                    "An existing engine bundle points to different weights."
                ) from None
    return root


def downloaded_bytes(name, asset):
    try:
        size = min(file_path(name).stat().st_size, asset["size"])
        if size == asset["size"]:
            return size
    except OSError:
        size = 0
    for root in managed_roots():
        try:
            size = max(size, asset["size"] - remaining_bytes(root, name, asset))
        except (OSError, ValueError):
            pass
    return size


def archive_verified(name, asset, path):
    for entry in config().get("libraries", []):
        info = entry.get("files", {}).get(name)
        if (
            not info
            or info.get("sha256") != asset["sha256"]
            or path != Path(entry["path"]) / info["relative"]
        ):
            continue
        try:
            state = path.stat()
            return (
                state.st_size == asset["size"] and state.st_mtime_ns == info["mtime_ns"]
            )
        except OSError:
            return False
    return False


def indexed_files(archive, known):
    files = {}
    for name, asset in known.items():
        path = archive / name
        try:
            stat = path.stat()
            if not path.is_file() or not path.resolve().is_relative_to(archive):
                continue
        except (OSError, RuntimeError):
            continue
        info = {"relative": name, "size": stat.st_size, "mtime_ns": stat.st_mtime_ns}
        # Receipts are historical evidence. The launch path hashes archive bytes
        # independently before using an archive asset for the first time.
        receipt = path.with_name(path.name + ".verified.json")
        try:
            r = limited_json(receipt)
            if (
                stat.st_size == r.get("size") == asset["size"]
                and r.get("mtime_ns") == stat.st_mtime_ns
                and r.get("sha256") == asset["sha256"]
            ):
                info["sha256"] = asset["sha256"]
        except (OSError, ValueError, AttributeError):
            pass
        files[name] = info
    return files


def limited_json(path, limit=16 * 1024**2):
    with path.open("rb") as handle:
        content = handle.read(limit + 1)
    if len(content) > limit:
        raise ValueError("Manifest too large")
    return json.loads(content)


def host_device():
    from resources import device_identity, hardware

    return device_identity(hardware())


def archived_profiles(folder, files):
    templates = library.presets()
    models = {
        m["id"]: m for m in library.catalog() if all(n in files for n in m["required"])
    }
    try:
        references = limited_json(
            library.BASE.parent / "docs/reference-measurements.json"
        )
    except (ValueError, OSError):
        references = {}
    assignments = []
    accepted = {
        "full-context",
        "short-prompt",
        "coding-tools",
        "capacity-tested",
        "generated",
        "browser-actions",
    }
    for filename in (
        "profiles",
        "computer-use-profiles",
        "inkling-profiles",
        "qwen4-profiles",
        "hermes-profiles",
    ):
        try:
            saved = limited_json(folder / "manifests" / (filename + ".json"))[
                "profiles"
            ]
        except (OSError, ValueError, KeyError, TypeError):
            continue
        for row in saved:
            if (
                not isinstance(row, dict)
                or row.get("model") not in models
                or row.get("evidence") not in accepted
            ):
                continue
            if type(row.get("gpu_required_mib")) not in (int, float):
                continue
            for preset in templates:
                # Only shipped settings may become executable. Historical files
                # never supply command-line flags, paths or executable arguments.
                if row["model"] != preset["model"] or any(
                    row.get(k) != v for k, v in preset.items() if k != "id"
                ):
                    continue
                flags = (
                    "cpu_only",
                    "cpu_ffn_layers",
                    "cpu_moe_layers",
                    "no_kv_offload",
                    "no_op_offload",
                    "no_mmap",
                    "rope_scaling",
                    "batch",
                    "ubatch",
                    "threads",
                    "cache",
                    "cache_k",
                    "cache_v",
                    "qwen4_args",
                    "gpu_layers",
                    "engine",
                )
                if any(
                    k not in preset and row.get(k) not in (None, False, 0)
                    for k in flags
                ):
                    continue
                metrics = {
                    k: row[k]
                    for k in (
                        "gpu_required_mib",
                        "host_required_bytes",
                        "mean_decode_tps",
                        "aggregate_tps",
                        "wall_seconds",
                    )
                    if type(row.get(k)) in (int, float)
                    and math.isfinite(row[k])
                    and row[k] >= 0
                }
                if "gpu_required_mib" not in metrics:
                    continue
                try:
                    library.validate(dict(preset, **metrics))
                except ValueError:
                    continue
                # Public preset IDs were anonymized. Match trial variants using
                # their published measurement signature (rounded to four places).
                ref = references.get(preset["id"], {})
                matches_reference = (
                    bool(ref)
                    and ref.get("evidence") == row["evidence"]
                    and all(
                        math.isclose(value, ref[k], rel_tol=0, abs_tol=0.000051)
                        for k, value in metrics.items()
                        if k in ref
                    )
                    and metrics["gpu_required_mib"] == ref.get("gpu_required_mib")
                )
                score = (row.get("id") == preset["id"], matches_reference)
                if not any(score):
                    continue
                source_key = (filename, row.get("id"))
                assignments.append(
                    (
                        score,
                        source_key,
                        preset["id"],
                        dict(
                            metrics,
                            benchmark_evidence=row["evidence"],
                            source="local-archive",
                        ),
                    )
                )
    used = set()
    curves = {}
    for _, source, identity, metrics in sorted(
        assignments, key=lambda a: a[0], reverse=True
    ):
        if source not in used and identity not in curves:
            curves[identity] = metrics
            used.add(source)
    return curves


def _external_models(folder, known):
    # Scan on registration/refresh only. Group tensor shards by directory and
    # keep projection, adapter and encoder components out of the standalone list.
    from engines import inkling_weights

    managed_native = inkling_weights()
    known_files = {(Path(name).name, asset["size"]) for name, asset in known.items()}
    families = {}
    archive_layout = (folder / "manifests/catalog.json").is_file()
    base = folder / "models" if archive_layout else folder
    for parent, directories, names in os.walk(base, followlinks=False):
        directories[:] = [
            n
            for n in directories
            if not n.startswith(".")
            and n
            not in {
                "blobs",
                "refs",
                "runtime",
                "runtimes",
                "logs",
                "benchmarks",
                "outputs",
                "site-packages",
                "integration",
                "tokenizer",
                "loras",
                "vae",
            }
        ]
        for name in names:
            path = Path(parent) / name
            suffix = path.suffix.lower()
            if suffix not in {".gguf", ".ninfer", ".safetensors"}:
                continue
            if any(
                t in name.lower()
                for t in (
                    "mmproj",
                    "lora",
                    "vocab",
                    "vae",
                    "encoder",
                    "projector",
                    "adapter_model",
                )
            ):
                continue
            if suffix == ".safetensors" and not (
                (path.parent / "config.json").is_file()
                or (path.parent / "model.safetensors.index.json").is_file()
            ):
                continue
            try:
                if not path.resolve().is_relative_to(folder):
                    continue
                size = path.stat().st_size
            except (OSError, RuntimeError):
                continue
            if (
                not size
                or (name, size) in known_files
                or path.resolve() == managed_native
            ):
                continue
            if any(
                "encoder" in part.lower()
                for part in path.parent.relative_to(folder).parts
            ):
                continue
            title = (
                path.parent.name
                if suffix == ".safetensors"
                else re.sub(r"-\d{5}-of-\d{5}$", "", path.stem)
            )
            if suffix == ".safetensors" and path.parent.parent.name == "snapshots":
                title = path.parent.parent.parent.name.removeprefix("models--").replace(
                    "--", "/"
                )
            key = (str(path.parent.relative_to(folder)), title, suffix)
            families.setdefault(key, {})[str(path.relative_to(folder))] = size
    results = []
    for (parent, title, fmt), members in sorted(families.items()):
        expected = len(members)
        if fmt == ".safetensors":
            index = folder / parent / "model.safetensors.index.json"
            if index.is_file():
                try:
                    expected = len(set(limited_json(index)["weight_map"].values()))
                except (OSError, ValueError, KeyError, TypeError):
                    pass
        else:
            count = re.search(
                r"-[0-9]{5}-of-([0-9]{5})\.gguf$", next(iter(members)), re.IGNORECASE
            )
            if count:
                expected = int(count[1])
        results.append(
            external_entry(
                folder, parent + "/" + title + fmt, title, fmt[1:], members, expected
            )
        )
    from local_gguf import inspect_entry

    for entry in results:
        entry.update(inspect_entry(entry, folder))
    return results + ollama_models(folder)


def external_entry(folder, key, title, fmt, members, expected):
    identity = (
        "external-"
        + hashlib.sha256((str(folder) + "/" + key).encode()).hexdigest()[:20]
    )
    size = sum(members.values())
    state = "external" if len(members) >= expected else "partial"
    return {
        "id": identity,
        "name": title,
        "bytes": size,
        "total_bytes": size if state == "external" else None,
        "format": fmt,
        "kind": "local",
        "installed": True,
        "ready": False,
        "library_state": state,
        "members": members,
        "source_library": str(folder),
        "library_reason": "Local weights discovered. A compatible managed recipe is required to launch."
        if state == "external"
        else "One or more weight files are missing.",
        "harnesses": [],
        "required": [],
        "profiles": [],
        "load_profiles": [],
    }


def ollama_models(folder):
    manifests = folder / "manifests"
    if not (folder / "blobs").is_dir() or not manifests.is_dir():
        return []
    rows = []
    for path in manifests.glob("*/*/*/*"):
        try:
            if not path.is_file() or not path.resolve().is_relative_to(folder):
                continue
            layers = [
                layer
                for layer in limited_json(path).get("layers", [])
                if layer.get("mediaType")
                in {
                    "application/vnd.ollama.image.model",
                    "application/vnd.ollama.image.projector",
                    "application/vnd.ollama.image.adapter",
                }
            ]
            members = {}
            for layer in layers:
                digest = layer.get("digest", "")
                if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
                    continue
                relative = "blobs/" + digest.replace(":", "-", 1)
                blob = folder / relative
                if blob.is_file() and blob.resolve().is_relative_to(folder):
                    size = blob.stat().st_size
                    if size > 0 and size == layer.get("size"):
                        members[relative] = size
            if members:
                _, namespace, model, tag = path.relative_to(manifests).parts
                title = (
                    (namespace + "/" if namespace != "library" else "")
                    + model
                    + ":"
                    + tag
                )
                rows.append(
                    external_entry(
                        folder,
                        str(path.relative_to(folder)),
                        title,
                        "ollama",
                        members,
                        len(layers),
                    )
                )
        except (OSError, ValueError, AttributeError, TypeError):
            continue
    return rows


def scan(folder, local=False, previous=None):
    if not folder.is_dir():
        if previous:
            return previous
        raise ValueError(
            "This model library is offline or the directory does not exist."
        )
    assets = library.assets()
    files = indexed_files(folder, assets)
    entry = {
        "path": str(folder),
        "files": files,
        "external": _external_models(folder, assets),
        "models": [
            m["id"] for m in library.catalog() if any(n in files for n in m["required"])
        ],
        "local_measurements": local,
    }
    if local:
        device = (previous or {}).get("device") or host_device()
        entry.update(device=device, profiles=archived_profiles(folder, files))
    return entry


@lru_cache(maxsize=4)
def current_device(index, backend):
    return host_device()


def imported_profiles():
    entries = [e for e in config().get("libraries", []) if e.get("profiles")]
    if not entries:
        return {}
    actual = current_device(os.getenv("AI_VAULT_GPU"), os.getenv("AI_VAULT_BACKEND"))
    return {
        identity: profile
        for e in entries
        if e.get("device") == actual
        for identity, profile in e["profiles"].items()
    }


def local_task(folder, members):
    """Read a task from the model's own directory when a loose file has no Hub record."""
    if not members:
        return None
    directory = (folder / next(iter(members))).parent
    for name in ("README.md", "config.json"):
        path = directory / name
        try:
            if not path.is_file() or not path.resolve().is_relative_to(folder):
                continue
            if name == "README.md":
                with path.open("rb") as stream:
                    head = stream.read(32768).decode("utf-8").replace("\r\n", "\n")
                if head.startswith("---\n"):
                    parts = head.split("\n---", 1)
                    if len(parts) == 2:
                        field = re.search(r"(?m)^pipeline_tag:[ \t]*([a-z][a-z0-9-]{1,64})[ \t]*$", parts[0])
                        if field:
                            return field[1]
            else:
                data = limited_json(path, 256 * 1024)
                if not isinstance(data, dict):
                    continue
                task = data.get("pipeline_tag")
                if isinstance(task, str) and re.fullmatch(r"[a-z][a-z0-9-]{1,64}", task):
                    return task
                architectures = data.get("architectures")
                if not isinstance(architectures, list):
                    continue
                for arch in architectures:
                    if not isinstance(arch, str):
                        continue
                    if arch.endswith("ForCausalLM"):
                        return "text-generation"
                    if arch.endswith("ForConditionalGeneration") and data.get("vision_config"):
                        return "image-text-to-text"
                    if arch.endswith("DraftModel"):
                        return "draft-model"
        except (OSError, RuntimeError, ValueError):
            continue
    return None


def external_models():
    rows = []
    for e in config().get("libraries", []):
        online = Path(e["path"]).is_dir()
        for indexed in e.get("external", []):
            if indexed["id"] in config().get("enabled", {}):
                continue
            row = dict(indexed)
            members = row.pop("members", {})
            if not online:
                row.update(
                    library_state="offline",
                    library_reason="Reconnect this model library.",
                    bytes=0,
                )
            elif members:
                if not row.get("task") and not row.get("can_enable"):
                    row["task"] = local_task(Path(e["path"]), members)
                size = 0
                for relative, expected in members.items():
                    path = Path(e["path"]) / relative
                    try:
                        if path.is_file() and path.resolve().is_relative_to(e["path"]):
                            size += min(path.stat().st_size, expected)
                    except (OSError, RuntimeError):
                        continue
                if size < sum(members.values()):
                    row.update(
                        bytes=size,
                        library_state="partial" if size else "missing",
                        installed=bool(size),
                        library_reason="One or more weight files are missing. Refresh this library.",
                    )
            if row["library_state"] != "external":
                row.update(can_enable=False, enable_reason=row["library_reason"])
            rows.append(row)
    return rows


def model_location(model, size, ready):
    for entry in config().get("libraries", []):
        if (
            (
                model["id"] in entry.get("models", [])
                or model.get("source_library") == entry["path"]
            )
            and not ready
            and not size
            and not Path(entry["path"]).is_dir()
        ):
            return {
                "installed": True,
                "library_state": "offline",
                "source_library": entry["path"],
                "library_reason": "Reconnect this model library.",
            }
    complete = size == model.get("total_bytes")
    return {
        "installed": bool(size or ready),
        "library_state": "ready"
        if ready
        else "unverified"
        if complete
        else "partial"
        if size
        else "missing",
    }


def summary():
    cfg = config()
    directory = download_dir()
    try:
        current = write_destination()
        existing = next((p for p in (current, *current.parents) if p.is_dir()), None)
        free = shutil.disk_usage(existing).free if existing else None
    except (OSError, ValueError):
        free = None
    return {
        "download_path": str(directory),
        "cleanup_on_unload": bool(cfg.get("cleanup_on_unload")),
        "disk_free_bytes": free,
        "libraries": [
            {
                "path": e["path"],
                "online": Path(e["path"]).is_dir(),
                "models": len(e.get("models", [])) + len(e.get("external", [])),
            }
            for e in cfg.get("libraries", [])
        ],
    }


def arguments(sub):
    cmd = sub.add_parser(
        "storage", help="Inspect storage and manage model libraries"
    ).add_subparsers(dest="operation")
    cmd.add_parser("rescan")
    cmd.add_parser("enable").add_argument("model")
    cmd.add_parser("set-downloads").add_argument("path")
    add = cmd.add_parser("add-library")
    add.add_argument("path")
    add.add_argument(
        "--local-measurements",
        action="store_true",
        help="Use this computer's own measured Vault recipes",
    )
    cmd.add_parser("cleanup-on-unload").add_argument("value", choices=("on", "off"))


def update(args):
    op = args.operation
    if not op:
        return summary()
    if op == "enable":
        from local_gguf import enable

        return enable(args.model)
    with library.lock():
        cfg = dict(config())
        if op == "set-downloads":
            path = Path(args.path).expanduser()
            if not path.is_absolute():
                raise ValueError("Enter an absolute folder path.")
            path = path.resolve()
            path.mkdir(parents=True, mode=0o700, exist_ok=True)
            with tempfile.TemporaryFile(dir=path):
                pass
            old = str(download_dir())
            cfg.update(
                download_path=str(path),
                previous=[
                    p
                    for p in dict.fromkeys([old, *cfg.get("previous", [])])
                    if p != str(path)
                ],
            )
        elif op == "cleanup-on-unload":
            cfg["cleanup_on_unload"] = args.value == "on"
        else:
            entries = {e["path"]: e for e in cfg.get("libraries", [])}
            if op == "add-library":
                path = Path(args.path).expanduser()
                if not path.is_absolute():
                    raise ValueError("Enter an absolute folder path.")
                path = path.resolve()
                entries[str(path)] = scan(
                    path,
                    args.local_measurements
                    or entries.get(str(path), {}).get("local_measurements", False),
                    previous=entries.get(str(path)),
                )
            else:
                paths = list(entries)
                hf = Path(
                    os.environ.get("HF_HUB_CACHE")
                    or Path(
                        os.environ.get("HF_HOME") or Path.home() / ".cache/huggingface"
                    )
                    / "hub"
                )
                ollama = Path(
                    os.environ.get("OLLAMA_MODELS") or Path.home() / ".ollama/models"
                )
                for folder in (
                    Path.home() / "AI-Vault",
                    Path.home() / "Models",
                    hf,
                    ollama,
                    Path.home() / ".lmstudio/models",
                    Path.home() / ".cache/lm-studio/models",
                    Path.home() / ".cache/llama.cpp",
                ):
                    if folder.is_dir() and str(folder.resolve()) not in paths:
                        paths.append(str(folder.resolve()))
                for path in paths:
                    previous = entries.get(path, {})
                    entries[path] = scan(
                        Path(path), previous.get("local_measurements", False), previous
                    )
            cfg["libraries"] = list(entries.values())
        write_json(library.STATE / "storage.json", cfg)
    return dict(summary(), message="Storage settings updated")


def initialize():
    # A custom controller root is an isolated workspace. Automatic discovery
    # belongs only to the default desktop library.
    if library.ROOT == library._default_root and "libraries" not in config():
        from argparse import Namespace

        update(Namespace(operation="rescan"))
