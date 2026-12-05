"""Measure and reuse local recipes for the selected weights, adapter and hardware."""

import hashlib
from http.client import HTTPException
import json
import os
from pathlib import Path
import subprocess
import time

from atomic_files import write_json
from engines import HARNESSES, binary, installed, llama_server
from hub import selected_adapter
from instances import allocatable, instances, performance_lock, start_configured
from library import STATE, assets, model_by_id, profile_for, read, verified
from recipe_trials import trial
from resources import gpu_id, hardware
import strata_runtime

GIB = 1024**3
HARNESS = {
    "llama": [("web", "llama.cpp chat"), ("api", "OpenAI-compatible API")],
    "ollama": [("api", "OpenAI-compatible API"), ("ollama-api", "Ollama API")],
    "strata": [("web", "Strata chat"), ("api", "OpenAI-compatible API")],
    "northcua": [("api", "Vision API")],
    "llama-inkling": [("api", "NInfer API")],
    "comfy": [("web", "ComfyUI workflow")],
    "speech": [("web", "Chatterbox speech UI")],
}


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()[:24]


def binary_stamp(executable):
    if not executable:
        return None
    path = Path(executable).resolve()
    stat = path.stat()
    return [str(path), stat.st_size, stat.st_mtime_ns]


def runtime_version(engine, model):
    if engine == "strata":
        cli, exe, directory, _ = strata_runtime.installation()
        if str(exe).startswith("component:"):
            data = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
            components = Path(
                os.environ.get("STRATA_COMPONENTS_DIR", data / "strata/components")
            )
            return [
                binary_stamp(cli),
                [
                    binary_stamp(p)
                    for p in sorted(
                        (components / "shapes/q4_lite").glob("**/strata-q4-lite")
                    )
                ],
            ]
        return [binary_stamp(cli), binary_stamp(exe)]
    if engine == "comfy":
        from engines import comfy_dir, comfy_python

        return [
            binary_stamp(comfy_dir() / "main.py"),
            binary_stamp(comfy_python()),
        ]
    if engine == "speech":
        from engines import speech_python

        return binary_stamp(speech_python())
    if engine == "llama-inkling":
        from engines import inkling_server, inkling_weights

        return [
            binary_stamp(inkling_server()),
            binary_stamp(inkling_weights()),
        ]
    if engine == "ollama":
        return binary_stamp(binary("AI_VAULT_OLLAMA", "ollama"))
    return binary_stamp(llama_server(model))


def engine_ids(model):
    choices = list(model["harnesses"])
    if model.get("kind") == "text" and model.get("model", "").lower().endswith(".gguf"):
        for engine in ("llama", "ollama"):
            if engine not in choices:
                choices.append(engine)
    return choices


def _options(model, hw):
    manifest = assets()
    adapter_error = ""
    try:
        adapter = selected_adapter(model["id"])
    except ValueError as error:
        adapter = None
        adapter_error = str(error) + " Reverify the selected add-on or detach it."

    rows = []
    signatures = [manifest[n]["sha256"] for n in model["required"]]
    if adapter:
        signatures.append(adapter["sha256"])
    signature = digest(signatures)
    ready = all(verified(n, manifest[n]) for n in model["required"])
    device = {
        k: hw.get(k)
        for k in (
            "backend",
            "device_name",
            "gpu_api",
            "architecture",
            "total_mib",
            "host_total_bytes",
            "reserve_mib",
            "unified_memory",
        )
    }
    device.update(
        gpu=gpu_id(),
        logical_cpus=os.cpu_count(),
        affinity=sorted(os.sched_getaffinity(0)),
    )
    for engine in engine_ids(model):
        present = installed(engine, model)
        reason = ""
        capacity_reason = ""
        if engine == "strata":
            match = strata_runtime.discovery_fit(model, hw)
            if not match["fits"]:
                capacity_reason = match["reason"]
        if adapter and engine != "llama":
            reason = "The selected GGUF adapter uses the llama.cpp harness."
        if (
            engine == "ollama"
            and sum(
                n.lower().endswith(".gguf") and "mmproj" not in Path(n).name.lower()
                for n in model["required"]
            )
            > 1
        ):
            reason = "This Ollama importer supports single-file GGUFs. Use llama.cpp for split weights."
        if not present and not reason:
            reason = {
                "llama": "Install llama-server or set AI_VAULT_LLAMA_SERVER.",
                "ollama": "Install Ollama or set AI_VAULT_OLLAMA.",
                "strata": "Install Strata Terminal and its Qwen4 engine.",
            }.get(engine, "Install the engine and configure its local runtime path.")
        if adapter_error:
            reason = adapter_error
        if not ready and not reason:
            reason = "Download and verify the model files first."
        stamp = digest(
            [
                3,
                model["id"],
                signature,
                device,
                engine,
                runtime_version(engine, model) if present else None,
            ]
        )
        file = STATE / "recipes" / (stamp + ".json")
        recipe = read(file) if file.is_file() and not reason else None
        can_optimize = not reason and not capacity_reason
        if capacity_reason and not reason:
            # A running model may itself occupy the memory needed for a fresh
            # launch. Its exact recipe and API clients are still usable.
            reuse = recipe and any(
                i["active"]
                and i["model"] == model["id"]
                and i["harness"] == engine
                and i["profile"]["id"] == recipe["profile"]["id"]
                for i in instances()
            )
            if not reuse:
                reason = capacity_reason
        rows.append(
            dict(
                id=engine,
                label=HARNESSES[engine][0],
                installed=present,
                available=not reason,
                reason=reason,
                can_optimize=can_optimize,
                optimize_reason=capacity_reason or reason,
                optimized=bool(recipe),
                adapter_attached=bool(adapter),
                recipe=recipe,
                signature=stamp,
                asset_signature=signature,
                harnesses=[dict(id=i, label=l) for i, l in HARNESS[engine]],
            )
        )
    return rows, adapter


def preferred(rows):
    successes = [r for r in rows if r["available"] and r["recipe"]]
    if not successes:
        return None
    return min(successes, key=lambda r: score(r["recipe"]["measurement"]))["id"]


def score(result):
    return (
        -result["tokens_per_second"]
        if "tokens_per_second" in result
        else result["elapsed_seconds"]
    )


def options(model):
    rows, _ = _options(model_by_id(model), hardware())
    return dict(model=model, engines=rows, recommended=preferred(rows))


def candidates(model, option, adapter, hw, context, sessions=1):
    engine = option["id"]
    threads = min(32, len(os.sched_getaffinity(0)))
    physical = max(1, threads // 2)
    files = assets()
    size = sum(files[n]["size"] for n in model["required"]) + (
        adapter["size"] if adapter else 0
    )
    can_cpu = size + 2 * GIB < (hw.get("host_available_bytes") or 0)
    use_gpu = (hw.get("free_mib") or 0) > hw.get("reserve_mib", 4096) + 256
    common = dict(
        recipe_engine=engine,
        model=model["id"],
        context=min(context, model.get("max_context") or context),
        sessions=sessions,
        asset_signature=option["asset_signature"],
        reserve_mib=hw.get("reserve_mib", 4096),
        api_model=model["id"],
    )
    if adapter:
        common.update(adapter_path=adapter["path"], adapter=adapter["id"])
    variants = []
    if engine in ("llama", "ollama"):
        if (
            engine == "ollama"
            and hw.get("disk_free_bytes") is not None
            and hw["disk_free_bytes"] < size
        ):
            # Ollama creates a private local blob. A cached blob can be reused.
            digest_id = files[model["model"]]["sha256"]
            if not (STATE / "ollama/models/blobs" / ("sha256-" + digest_id)).is_file():
                raise ValueError(
                    "Ollama needs disk space for a private import of the GGUF."
                )
        if use_gpu and size < (
            (hw["free_mib"] - common["reserve_mib"]) * 1024**2
            + (
                0
                if hw.get("unified_memory")
                else max(0, (hw.get("host_available_bytes") or 0) - 2 * GIB)
            )
        ):
            variants += [
                dict(threads=count, batch=batch)
                for count, batch in ((physical, 128), (threads, 256))
            ]
        if can_cpu:
            variants.append(dict(cpu_only=True, threads=physical, batch=128))
            if not use_gpu:
                variants.append(dict(cpu_only=True, threads=threads, batch=256))
    elif engine == "strata":
        common.update(
            context=max(8192, common["context"]),
            strata_backend={"nvidia": "cuda", "amd": "hip"}[hw["backend"]],
            api_model=Path(model["model"]).stem.lower(),
            resident_mib=min(
                max(128, (hw["host_available_bytes"] // 1024**2) - 10 * 1024),
                max(128, files[model["model"]]["size"] // 1024**2),
            ),
        )
        variants = [dict(batch=chunk) for chunk in (128, 256)]
    elif engine == "comfy":
        common.update(context=0)
        variants = (
            [dict(comfy_mode=mode) for mode in ("--lowvram", "--normalvram")]
            if use_gpu
            else []
        )
        if not use_gpu and can_cpu:
            variants.append(dict(cpu_only=True, comfy_mode="--cpu"))
    elif engine == "speech":
        common.update(context=0)
        if use_gpu and hw.get("backend") in ("nvidia", "amd"):
            variants.append({})
        if can_cpu:
            variants.append(dict(cpu_only=True))
    elif engine == "northcua" and use_gpu:
        variants = [dict(gpu_layers=n) for n in (0, model.get("gpu_layers", 99))]
    elif engine == "llama-inkling" and use_gpu:
        template = profile_for(model["id"])
        common.update(template)
        variants = [{}]
    for v in variants:
        p = dict(common, **v)
        p["id"] = "local-" + digest([option["signature"], p])
        if engine == "ollama":
            p["api_model"] = "vault-" + option["asset_signature"] + ":" + p["id"]
        yield p


def candidate_label(p):
    if p["recipe_engine"] in ("llama", "ollama"):
        placement = "CPU" if p.get("cpu_only") else "Auto GPU offload"
        return f"{placement} · batch {p['batch']} · {p['threads']} threads"
    if p.get("comfy_mode"):
        return p["comfy_mode"].lstrip("-")
    if p.get("batch"):
        return f"Batch {p['batch']}"
    if "gpu_layers" in p:
        return f"{p['gpu_layers']} GPU layers"
    return "CPU" if p.get("cpu_only") else "Native runtime"


def planned_rows(definition, engine, context, sessions, hw, rows, adapter):
    if type(sessions) is not int or not 1 <= sessions <= 16:
        raise ValueError("Choose 1 to 16 simultaneous sessions.")
    if type(context) is not int or not 32 <= context <= 262144:
        raise ValueError("Choose 32 to 262144 tokens per session.")
    plans, unavailable = [], []
    for row in rows:
        if engine not in ("auto", row["id"]):
            continue
        if not row["can_optimize"]:
            unavailable.append(row["label"] + " · " + row["optimize_reason"])
            continue
        if sessions > 1 and (row["id"] != "llama" or definition["kind"] != "text"):
            unavailable.append(row["label"] + " · concurrent trials require a llama.cpp text model.")
            continue
        try:
            counts = (1, sessions) if sessions > 1 else (1,)
            configs = [config for count in counts
                       for config in candidates(definition, row, adapter, hw, context, count)]
        except ValueError as error:
            unavailable.append(row["label"] + " · " + str(error))
            continue
        if not configs:
            unavailable.append(row["label"] + " · insufficient usable memory for this workload.")
        plans.extend((row, config) for config in configs)
    return plans, unavailable


def plan(model, engine, context, sessions):
    definition = model_by_id(model)
    hw = allocatable(instances())
    rows, adapter = _options(definition, hw)
    proposals, issues = planned_rows(definition, engine, context, sessions, hw, rows, adapter)
    from recipe_forecast import ceiling
    return dict(model=model, kind=definition["kind"], context=context, sessions=sessions, engine=engine,
                ceiling=ceiling(definition, hw, adapter), issues=issues,
                concurrent=definition["kind"] == "text" and engine in ("llama","auto") and
                    any(r["id"] == "llama" and r["can_optimize"] for r in rows),
                candidates=[dict(id=p["id"], engine=row["id"], label=candidate_label(p),
                                 sessions=p["sessions"], context=p["context"]) for row,p in proposals])


def optimize(model, engine="auto", context=2048, timeout=120, sessions=1, candidate_ids=None):
    from optimization_jobs import progress

    if (
        type(context) is not int
        or not 32 <= context <= 262144
        or not 5 <= timeout <= 1800
    ):
        raise ValueError(
            "Choose a context of 32–262144 tokens and a per-trial timeout of 5–1800 seconds"
        )
    definition = model_by_id(model)
    successes, trials = [], []
    with performance_lock(tuning=True):
        active = instances()
        hw = allocatable(active)
        rows, adapter = _options(definition, hw)
        plans, issues = planned_rows(definition, engine, context, sessions, hw, rows, adapter)
        if not plans:
            raise ValueError("No available configuration. " + " ".join(issues))
        if candidate_ids is not None:
            chosen = set(candidate_ids)
            if not chosen or chosen - {p["id"] for _, p in plans}:
                raise ValueError("The selected configurations changed. Reopen the comparison to update its plan.")
            plans = [(r, p) for r, p in plans if p["id"] in chosen]
        from recipe_forecast import ceiling
        progress("Plan", "Comparison ready.", loops_total=len(plans), ceiling=ceiling(definition, hw, adapter))
        selected = [row for row in rows if any(r["id"] == row["id"] for r, _ in plans)]
        for row in selected:
            passed = []
            for index, (planned, config) in enumerate(plans, 1):
                if planned["id"] != row["id"]:
                    continue
                label = candidate_label(config)
                progress("Benchmark", f"{row['label']} · trial {index} of {len(plans)}", loop=index,
                         label=label, engine=row["id"], profile=config["id"],
                         context=config.get("context"), sessions=config.get("sessions"))
                try:
                    fresh = options(model)
                    if not any(
                        o["signature"] == row["signature"] and o["available"]
                        for o in fresh["engines"]
                    ):
                        raise ValueError(
                            "The model files, selected adapter, engine or hardware changed during optimization"
                        )
                    active = instances()
                    measure = trial(
                        definition, config, allocatable(active), active, timeout
                    )
                except (
                    OSError,
                    KeyError,
                    TypeError,
                    HTTPException,
                    ValueError,
                    subprocess.SubprocessError,
                ) as err:
                    progress("Trial failed", str(err)[:900], loop=index)
                    trials.append(
                        dict(
                            engine=row["id"],
                            profile=config,
                            status="failed",
                            reason=str(err),
                        )
                    )
                    continue
                profile = dict(
                    config,
                    gpu_required_mib=measure["gpu_required_mib"],
                    host_required_bytes=measure["host_required_bytes"],
                    evidence=measure["evidence"],
                )
                result = dict(
                    engine=row["id"],
                    status="passed",
                    profile=profile,
                    measurement=measure,
                )
                progress("Measured", "Generation trial passed.", loop=index, measurement=measure)
                passed.append(result)
                trials.append(result)
            if passed:
                target = max(p["sessions"] for r, p in plans if r["id"] == row["id"])
                qualified = [item for item in passed if item["profile"]["sessions"] == target]
                winner = min(qualified or passed, key=lambda r: score(r["measurement"]))
                recipe = dict(
                    winner,
                    model=model,
                    measured_at=int(time.time()),
                    target_sessions=target,
                    target_verified=bool(qualified),
                    api_model=winner["profile"]["api_model"],
                    context=winner["profile"]["context"],
                    harnesses=row["harnesses"],
                    signature=row["signature"],
                )
                previous = row.get("recipe") or {}
                history = [*previous.get("tested", []), *passed]
                if previous.get("profile") and previous.get("measurement"):
                    history.insert(0, {k: previous[k] for k in ("profile","measurement")})
                recipe["tested"] = list({item["profile"]["id"]: item for item in history}.values())
                write_json(STATE / "recipes" / (row["signature"] + ".json"), recipe)
                progress("Saved recipe", row["label"] + " · " + winner["profile"]["id"])
                successes.append(recipe)
                row.update(optimized=True, recipe=recipe)
    recommended = preferred(
        [r for r in selected if r["id"] in {s["engine"] for s in successes}]
    )
    outcome = dict(
        model=model, recipes=successes, trials=trials, recommended=recommended
    )
    if not successes:
        outcome.update(
            error="No configuration completed a generation trial. "
            + (trials[-1]["reason"] if trials else "")
        )
    return outcome


def run(model, engine="auto", instance=None):
    state = options(model)
    engine = state["recommended"] if engine == "auto" else engine
    row = next((r for r in state["engines"] if r["id"] == engine), None)
    if not row or not row["available"] or not row["recipe"]:
        raise ValueError(
            "Auto optimize the selected model and engine on this computer first."
        )
    profile = row["recipe"]["profile"]
    result = start_configured(model_by_id(model), engine, profile, instance=instance)
    return dict(result, engine=engine, harnesses=row["harnesses"])
