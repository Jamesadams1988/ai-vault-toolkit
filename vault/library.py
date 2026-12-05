"""Read the packaged catalog and manage receipts and budgets in a user's vault."""

import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path

from atomic_files import write_json
from asset_transfer import remaining_bytes
from profiles import validate


def asset_path(name):
    from storage import file_path
    return file_path(name)


def download_root(write=False):
    from storage import download_dir, write_destination
    return write_destination() if write else download_dir()

BASE = Path(__file__).resolve().parent
DATA = BASE / "data"
_default_root = (
    Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
    / "ai-vault-toolkit"
)
ROOT = Path(os.environ.get("AI_VAULT_ROOT", _default_root)).expanduser().resolve()
STATE = ROOT / "state"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def hub_manifest_path():
    return ROOT / "manifests/hub.json"


def hub_manifest():
    path = hub_manifest_path()
    return read(path) if path.is_file() else dict(models={}, assets={}, adapters={}, selected={})


def imported_models():
    from storage import config
    return list(hub_manifest()["models"].values()) + [r["model"] for r in config().get("enabled", {}).values()]


def catalog():
    return read(DATA / "catalog.json")["models"] + imported_models()


def assets():
    from storage import config
    local = {r["model"]["model"]: r["asset"] for r in config().get("enabled", {}).values()}
    return {**read(DATA / "assets.json"), **hub_manifest()["assets"], **local}


def missing_bytes(name, asset):
    if verified(name, asset):
        return 0
    try:
        return remaining_bytes(download_root(), name, asset)
    except OSError:
        # Discovery can still report a conservative size when a path is inaccessible.
        return asset["size"]


def model_by_id(identity):
    for model in catalog():
        if model["id"] == identity:
            return model
    raise ValueError("Unknown model")


def presets():
    imported = [
        dict(id=m["id"] + "-default", model=m["id"], context=m["context"], sessions=1)
        for m in imported_models()
    ]
    return read(DATA / "presets.json")["profiles"] + imported


def registry():
    local = ROOT / "manifests/profiles.json"
    budgets = {p["id"]: p for p in read(local)["profiles"]} if local.exists() else {}
    from storage import imported_profiles
    imported = imported_profiles()
    rows = []
    for template in presets():
        profile = dict(template, name=template["id"], evidence="template")
        if template["id"] in budgets:
            values = budgets[template["id"]]
            if values.get("model") != template["model"]:
                raise ValueError("Local budget has a mismatched model")
            profile["gpu_required_mib"] = values["gpu_required_mib"]
            if "host_required_bytes" in values:
                profile["host_required_bytes"] = values["host_required_bytes"]
            profile = validate(dict(profile, evidence="local-budget"))
        archived = imported.get(template["id"])
        if archived and ("gpu_required_mib" not in profile or archived["gpu_required_mib"] == profile["gpu_required_mib"]):
            measured = dict(archived)
            if "host_required_bytes" in profile:
                measured["host_required_bytes"] = profile["host_required_bytes"]
            profile = validate(dict(profile, **measured, evidence="local-budget"))
        rows.append(profile)
    return rows


def profile_for(model, profile_id=None, context=None, sessions=1):
    definition = model_by_id(model)
    rows = [p for p in registry() if p["model"] == model]
    if profile_id:
        for row in rows:
            if row["id"] == profile_id:
                return row
        raise ValueError("Unknown profile for selected model")
    rows = [
        p
        for p in rows
        if p["sessions"] == sessions
        and (
            not context
            or p["context"] == context
            or definition["kind"] not in ("text", "computer-use")
        )
    ]
    if not rows:
        raise ValueError(
            "No preset with that context and session count. Select an explicit --profile."
        )
    return min(rows, key=lambda p: p.get("gpu_required_mib", float("inf")))


@contextlib.contextmanager
def lock():
    STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (STATE / "controller.lock").open("a") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        yield


def calibrate(model, identity, gpu_mib, host_mib=None):
    if gpu_mib < 0 or (host_mib is not None and host_mib < 0):
        raise ValueError("Resource budgets must be nonnegative")
    template = profile_for(model, identity)
    if not gpu_mib and not template.get("cpu_only"):
        raise ValueError("GPU-backed profiles require a positive measured peak")
    values = dict(id=identity, model=model, gpu_required_mib=gpu_mib)
    if host_mib is not None:
        values["host_required_bytes"] = host_mib * 1024**2
    if (
        any(
            template.get(k)
            for k in ("cpu_only", "cpu_moe_layers", "cpu_ffn_layers", "no_kv_offload")
        )
        and not host_mib
    ):
        raise ValueError(
            "Measure host memory and include --host-mib for CPU/offloaded profiles"
        )
    validate(dict(template, **values))
    with lock():
        path = ROOT / "manifests/profiles.json"
        rows = read(path)["profiles"] if path.is_file() else []
        write_json(
            path, {"profiles": [p for p in rows if p.get("id") != identity] + [values]}
        )
    return values


def receipt_path(name):
    return STATE / "verified" / (hashlib.sha256(name.encode()).hexdigest() + ".json")


def fingerprint(stat):
    return [stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns]


def record_asset(name, asset):
    def record(stat):
        write_json(receipt_path(name), dict(file=fingerprint(stat), sha256=asset["sha256"]))
    return record


def locally_verified(name, asset):
    try:
        record = read(receipt_path(name))
        return record["sha256"] == asset["sha256"] and record["file"] == fingerprint(
            asset_path(name).stat()
        )
    except (OSError, ValueError, KeyError, TypeError):
        return False


def verified(name, asset):
    from storage import archive_verified
    try:
        return locally_verified(name, asset) or archive_verified(name, asset, asset_path(name))
    except (OSError, RuntimeError):
        return False


def verify(model):
    entries = assets()
    for name in model_by_id(model)["required"]:
        asset = entries[name]
        if locally_verified(name, asset):
            continue
        path = asset_path(name)
        if not path.is_file() or path.stat().st_size != asset["size"]:
            raise ValueError("Missing or incomplete asset: " + name)
        with path.open("rb") as handle:
            before = fingerprint(os.fstat(handle.fileno()))
            digest = hashlib.file_digest(handle, "sha256").hexdigest()
        if before != fingerprint(path.stat()) or digest != asset["sha256"]:
            raise ValueError("Asset changed or SHA-256 mismatch: " + name)
        write_json(receipt_path(name), dict(file=before, sha256=digest))
    return dict(model=model, message="Verified each required catalog asset")
