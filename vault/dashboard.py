"""Live capacity and measured launch choices for the desktop dashboard."""

from contextlib import contextmanager
import os
import subprocess
import time
import unicodedata

import instances as services
import library
import recipes
import resources
from atomic_files import write_json

MIB = 1024**2
COMMANDS = ("dashboard", "preview", "load", "workspace")


def add_arguments(sub):
    sub.add_parser("dashboard").add_argument("--usage", action="store_true")
    for command in ("preview", "load"):
        parser = sub.add_parser(command)
        parser.add_argument("model")
        parser.add_argument("--engine", default="auto")
        parser.add_argument("--profile")
        if command == "load":
            parser.add_argument("--instance")
    workspaces = sub.add_parser("workspace").add_subparsers(
        dest="operation", required=True
    )
    workspaces.add_parser("list")
    for command in ("save", "restore", "delete", "move-up", "move-down"):
        workspaces.add_parser(command).add_argument("name")


def mib(value):
    return value / MIB if value is not None else None


def pool_for(hw):
    if hw.get("unified_memory"):
        return "shared"
    if hw.get("total_mib") is not None or hw.get("backend", "cpu") != "cpu":
        return "gpu"
    return "host"


def in_pool(profile, pool):
    gpu = profile.get("gpu_required_mib")
    host = mib(profile.get("host_required_bytes"))
    if pool == "gpu":
        return gpu
    if pool == "host" or profile.get("cpu_only"):
        return host
    return gpu + (host or 0) if gpu is not None else None


def room(resources_left, pool):
    if pool == "gpu":
        free = resources_left.get("free_mib")
        reserve = resources.RESERVE_MIB
    else:
        free = mib(resources_left.get("host_available_bytes"))
        reserve = resources.HOST_RESERVE_BYTES / MIB
    return max(0, free - reserve) if free is not None else None


def sample(rows):
    """Use one hardware reading and one PID observation per instance for this snapshot."""
    device = resources.hardware()
    # An unsupported per-process sensor cannot establish zero observed usage.
    gpu = resources.gpu_by_pid() if device.get("gpu_api") == "nvidia-smi" else {}
    anon = resources.host_anon_by_pid(rows)
    left = services.allocatable(rows, device=device, usage=gpu, anonymous=anon)
    pool = pool_for(device)
    bands = []
    for row in rows:
        if not row.get("active"):
            continue
        pid = row.get("pid")
        on_device = row.get("gpu") == resources.gpu_id()
        gpu_observed = gpu.get(pid) if on_device else None
        row["observed_gpu_mib"] = gpu_observed
        row["observed_host_mib"] = mib(anon.get(pid))
        if pool == "gpu":
            row["observed_mib"] = gpu_observed
        elif pool == "host" or row["profile"].get("cpu_only"):
            row["observed_mib"] = row["observed_host_mib"]
        else:
            # Anonymous RSS is only part of a shared GPU allocation.
            row["observed_mib"] = None
        if pool == "gpu" and not on_device:
            continue
        profile = row["profile"]
        if pool != "gpu" and (row.get("device") or {}).get("unified_memory"):
            budget = in_pool(profile, "shared")
        elif pool == "shared" and not on_device:
            budget = in_pool(profile, "host")
        else:
            budget = in_pool(profile, pool)
        bands.append(dict(model=row["model"], instance=row["id"], mib=budget))

    budget = (
        sum(b["mib"] for b in bands)
        if all(b["mib"] is not None for b in bands)
        else None
    )
    total = (
        device.get("total_mib")
        if pool == "gpu"
        else mib(device.get("host_total_bytes"))
    )
    reserve = (
        resources.RESERVE_MIB if pool == "gpu" else resources.HOST_RESERVE_BYTES / MIB
    )
    available = room(left, pool) if budget is not None else None
    used = device.get("used_mib") if pool == "gpu" else None
    if (
        pool != "gpu"
        and total is not None
        and device.get("host_available_bytes") is not None
    ):
        used = max(0, total - mib(device["host_available_bytes"]))
    # Also covers driver limits and conservative reservation when PID attribution is unavailable.
    other = None
    if None not in (available, total, budget):
        other = max(0, total - (budget + available + reserve))
    cap = dict(
        pool=pool,
        total_mib=total,
        budget_mib=budget,
        used_mib=used,
        reserve_mib=reserve,
        available_mib=available,
        external_mib=other,
        bands=bands,
    )
    return device, left, cap


def choices(model, device, profiles):
    """Accept local measured recipes and calibrated native presets, never disk estimates."""
    engines, adapter = recipes._options(model, device)
    result = []
    best = recipes.preferred(engines)
    for engine in sorted(engines, key=lambda e: e["id"] != best):
        if engine.get("available") and engine.get("recipe"):
            winner = engine["recipe"]["profile"]
            result.append((engine["id"], winner))
            result.extend((engine["id"], trial["profile"]) for trial in engine["recipe"].get("tested", [])
                          if trial["profile"]["id"] != winner["id"])
    native = model["harnesses"][0]
    native_option = next((e for e in engines if e["id"] == native), {})
    if (
        native_option.get("available")
        and not adapter
        and native not in ("strata", "ollama")
    ):
        calibrated = [
            p
            for p in profiles
            if p["model"] == model["id"] and p.get("evidence") == "local-budget"
        ]
        result.extend(
            (native, p)
            for p in sorted(calibrated, key=lambda p: in_pool(p, pool_for(device)) or 0)
        )
    return result, engines


def select(model, device, profiles, engine="auto", profile=None):
    candidates, engines = choices(model, device, profiles)
    for candidate, p in candidates:
        if engine in ("auto", candidate) and (not profile or profile == p["id"]):
            return candidate, p, ""
    if profile:
        return (
            None,
            None,
            "This measured profile is unavailable. Check the engine, adapter and model configuration.",
        )
    settings = [e for e in engines if engine in ("auto", e["id"])]
    if settings and not any(e["available"] for e in settings):
        reason = " ".join(
            dict.fromkeys(e["reason"] for e in settings if e.get("reason"))
        )
    else:
        reason = "Needs a fit check. Run Auto optimize to measure this model and engine on this computer."
    return None, None, reason or "This engine is unavailable."


def projection(profile, left, cap):
    pool = cap["pool"]
    available = cap["available_mib"]
    required = in_pool(profile, pool) if profile else None
    gpu = profile.get("gpu_required_mib") if profile else None
    host = mib(profile.get("host_required_bytes")) if profile else None
    if pool == "shared" and gpu is not None:
        host = (host or 0) + gpu
    host_available = room(left, "host")
    gpu_available = room(left, "gpu")

    def deficit(need, free):
        return max(0, need - free) if None not in (need, free) else None

    # If the system already dipped into protected headroom, making room must
    # recover that deficit as well as the proposed model's budget.
    gpu_short = (
        deficit(
            gpu + resources.RESERVE_MIB,
            left.get("free_balance_mib", left.get("free_mib")),
        )
        if gpu is not None
        else None
    )
    host_short = (
        deficit(
            host + resources.HOST_RESERVE_BYTES / MIB,
            mib(left.get("host_balance_bytes", left.get("host_available_bytes"))),
        )
        if host is not None
        else None
    )
    result = resources.fit(profile, left) if profile else {}
    code = result.get("code")
    limiting = {"insufficient_ram": "host", "insufficient_vram": "gpu"}.get(code)
    state = "conflict" if limiting else "fits" if result.get("fits") else "unknown"
    reason = result.get("reason") or ""
    if required is None and state == "fits":
        state = "unknown"
        reason = "The model budget for this memory pool has not been measured."
    if (
        available is None
        and state == "fits"
        and not (pool == "gpu" and profile.get("cpu_only"))
    ):
        state = "unknown"
        reason = "Available capacity could not be established."
    remaining = (
        max(0, available - required) if None not in (available, required) else None
    )
    return dict(
        state=state,
        reason=reason,
        code=code,
        pool=pool,
        required_mib=required,
        available_mib=available,
        remaining_mib=remaining,
        shortfall_mib=host_short
        if limiting == "host"
        else gpu_short
        if limiting == "gpu"
        else deficit(required, available),
        limiting_pool=limiting,
        host_required_mib=host,
        host_available_mib=host_available,
        host_shortfall_mib=host_short,
        gpu_required_mib=gpu,
        gpu_available_mib=gpu_available,
    )


def inspect(args):
    model = library.model_by_id(args.model)
    device, left, cap = sample(services.instances())
    engine, profile, reason = select(
        model, device, library.registry(), args.engine, args.profile
    )
    preview = projection(profile, left, cap)
    if reason:
        preview["reason"] = reason
    return (
        model,
        profile,
        dict(
            preview,
            model=model["id"],
            engine=engine,
            profile=profile["id"] if profile else None,
        ),
    )


def extend_dashboard(status, device, left, cap):
    for model in status["models"]:
        model.update(
            budget_mib=None, engine=None, default_profile=None, load_profiles=[]
        )
        if not model["ready"]:
            continue
        candidates, engines = choices(model, device, model["profiles"])
        measurements = {
            (e["id"], trial["profile"]["id"]): trial.get("measurement", {})
            for e in engines if e.get("recipe") and e["recipe"].get("profile")
            for trial in [e["recipe"], *e["recipe"].get("tested", [])]
        }
        model["load_profiles"] = [
            dict(engine=e, profile=p, preview=projection(p, left, cap), measurement=measurements.get((e, p["id"]), {}))
            for e, p in candidates
        ]
        if not any(choice["preview"]["state"] == "fits" for choice in model["load_profiles"]):
            from recipe_forecast import suggestions
            if any(e["id"] == "llama" and e.get("can_optimize") for e in engines):
                model["fit_suggestions"] = suggestions(model, model["load_profiles"],
                    cap.get("available_mib") if cap.get("pool") == "gpu" else None, room(left, "host"),
                    adapter_attached=any(e.get("adapter_attached") for e in engines))
        if candidates:
            engine, profile = candidates[0]
            model.update(
                budget_mib=in_pool(profile, cap["pool"]),
                engine=engine,
                default_profile=profile["id"],
            )
    status.update(capacity=cap, workspaces=workspace_list(), sampled_at=time.time())
    return status


def workspace_path():
    return library.STATE / "workspaces.json"


def workspace_list():
    path = workspace_path()
    return library.read(path)["workspaces"] if path.exists() else []


def workspace_name(value):
    name = value.strip()
    if (
        not name
        or len(name) > 80
        or any(unicodedata.category(c).startswith("C") for c in name)
    ):
        raise ValueError("Choose a workspace name of 1 to 80 printable characters.")
    return name


@contextmanager
def on_device(index):
    """The controller runs per command. Scope each restore operation to its saved GPU."""
    if not isinstance(index, str) or not index.isdecimal():
        raise ValueError("Workspace contains an invalid device index.")
    previous = os.environ.get("AI_VAULT_GPU")
    os.environ["AI_VAULT_GPU"] = index
    try:
        yield
    finally:
        if previous is None:
            os.environ.pop("AI_VAULT_GPU", None)
        else:
            os.environ["AI_VAULT_GPU"] = previous


def save_instances():
    saved = []
    devices = {}
    for row in services.instances():
        if not row["active"]:
            continue
        index = row.get("gpu", resources.gpu_id())
        device = row.get("device")
        if device is None:
            # Service records from before workspace support only carried a GPU index.
            if index not in devices:
                with on_device(index):
                    devices[index] = resources.device_identity(resources.hardware())
            device = devices[index]
        saved.append(
            dict(
                id=row["id"],
                model=row["model"],
                engine=row["harness"],
                profile=row["profile"]["id"],
                gpu=index,
                device=device,
            )
        )
    return saved


def restore_locked(workspace):
    current = {r["id"]: r for r in services.instances() if r["active"]}
    plan = []
    profiles = library.registry()
    rows = list(current.values())
    # Plan the group before touching a service. Pending rows on other GPUs still
    # consume host RAM. Each actual start repeats admission against fresh telemetry.
    for entry in workspace["instances"]:
        identity = entry["id"]
        index = entry.get("gpu", resources.gpu_id())
        with on_device(index):
            device = resources.hardware()
            if entry.get("device") and entry["device"] != resources.device_identity(
                device
            ):
                raise ValueError(
                    f"The hardware for {identity} changed. Check its profile and save a new workspace."
                )
            active = current.get(identity)
            if active:
                if (
                    active["model"],
                    active["harness"],
                    active["profile"]["id"],
                    active.get("gpu"),
                ) != (entry["model"], entry["engine"], entry["profile"], index):
                    raise ValueError("Instance name already in use: " + identity)
                continue
            model = library.model_by_id(entry["model"])
            engine, profile, reason = select(
                model, device, profiles, entry["engine"], entry["profile"]
            )
            if not profile:
                raise ValueError(f"{model['name']}: {reason}")
            check = services.admission(model["id"], profile, rows)
            if not check["fits"]:
                raise ValueError(f"{model['name']}: {check['reason']}")
            rows.append(
                dict(
                    id=identity,
                    model=model["id"],
                    harness=engine,
                    gpu=index,
                    device=resources.device_identity(device),
                    active=True,
                    profile=profile,
                    pid=0,
                )
            )
            plan.append((identity, model, engine, profile, index))
    attempted = []
    try:
        for identity, model, engine, profile, index in plan:
            with on_device(index):
                attempted.append(identity)
                services.start_locked(model, engine, profile, identity)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        # Only units absent on entry can be stopped. This also covers a systemd launch timeout.
        failed = []
        for identity in reversed(attempted):
            try:
                services.stop_locked(identity)
            except (OSError, ValueError, subprocess.SubprocessError):
                failed.append(identity)
        if failed:
            raise ValueError(
                f"{error} Check these instances after rollback: {', '.join(failed)}"
            ) from error
        raise
    return dict(
        message=(
            f"Restored {workspace['name']}. Starting {len(plan)} instances; see Live for readiness."
            if plan
            else f"{workspace['name']} is already loaded."
        ),
        started=attempted,
    )


def workspace_command(args):
    if args.operation == "list":
        return dict(workspaces=workspace_list())
    name = workspace_name(args.name)
    if args.operation == "restore":
        with services.performance_lock(), library.lock():
            target = next((w for w in workspace_list() if w["name"] == name), None)
            if not target:
                raise ValueError("Workspace not found.")
            return restore_locked(target)
    with library.lock():
        rows = workspace_list()
        index = next((i for i, row in enumerate(rows) if row["name"] == name), None)
        if args.operation == "save":
            active = save_instances()
            if not active:
                raise ValueError("Load at least one model before saving a workspace.")
            record = dict(name=name, instances=active)
            if index is None:
                rows.append(record)
            else:
                rows[index] = record
            verb = "Saved"
        elif args.operation == "delete":
            if index is not None:
                rows.pop(index)
            verb = "Deleted"
        else:
            if index is None:
                raise ValueError("Workspace not found.")
            destination = max(0, min(len(rows) - 1, index + (-1 if args.operation == "move-up" else 1)))
            rows.insert(destination, rows.pop(index))
            verb = "Moved"
        write_json(workspace_path(), dict(workspaces=rows))
        return dict(message=verb + " " + name)


def run(args):
    if args.action == "workspace":
        return workspace_command(args)
    if args.action == "preview":
        return inspect(args)[2]
    with services.performance_lock(), library.lock():
        model, profile, view = inspect(args)
        if view["state"] != "fits":
            raise ValueError(view["reason"])
        return services.start_locked(
            model, view["engine"], profile, args.instance, add=True
        )
