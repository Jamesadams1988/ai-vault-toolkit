"""Find models with enough room for a download and a conservative starter workload."""

from functools import lru_cache

import library
from instances import allocatable, instances

MIB = 1 << 20
GIB = 1 << 30


def verdict(fits, placement, fit_label, reason):
    return dict(fits=fits, placement=placement, fit_label=fit_label, reason=reason)


def space_check(missing, hardware):
    if missing == 0:
        return None
    free = hardware.get("disk_free_bytes")
    if free is None:
        return verdict(
            False,
            "unknown",
            "Storage unknown",
            "Free space on the model drive could not be read.",
        )
    if missing + min(GIB, max(64 * MIB, missing // 20)) > free:
        return verdict(
            False,
            "storage",
            "Needs more storage",
            "The remaining files and a little working space must fit on the model drive.",
        )
    return None


def estimate(size, hardware, *, larger=False, missing=None, kind="text", references=()):
    if type(size) is not int or size <= 0:
        return verdict(
            False,
            "unknown",
            "Size unknown",
            "The publisher has not supplied a usable file size.",
        )
    space = space_check(size if missing is None else missing, hardware)
    if space:
        return space
    ram = hardware.get("host_available_bytes")
    if hardware.get("disk_memory_backed") and ram is not None:
        ram = max(0, ram - (size if missing is None else missing))
    if ram is None:
        return verdict(
            False,
            "unknown",
            "Memory unknown",
            "Available system memory could not be read.",
        )
    host_budget = max(0, ram - 2 * GIB)
    gpu_free = hardware.get("free_mib")
    reserve = hardware.get("reserve_mib", 4096) * MIB
    gpu_budget = max(0, gpu_free * MIB - reserve) if gpu_free is not None else 0
    unified = hardware.get("unified_memory", False)
    if kind != "text":
        for row in references:
            gpu_peak = row.get("gpu_required_mib")
            if gpu_peak is None or gpu_peak <= 0:
                if (
                    row.get("cpu_only")
                    and 0 < row.get("host_required_bytes", 0) <= host_budget
                ):
                    return verdict(
                        True,
                        "ram",
                        "Fits system memory",
                        "A local CPU profile fits the available RAM.",
                    )
                continue
            need_gpu = gpu_peak * MIB
            need_host = row.get("host_required_bytes")
            reason = "Free memory covers a recorded profile for this workflow."
            if need_host is None:
                need_host = size + max(GIB, size // 4)
                reason = "Uses recorded graphics memory and an estimated system memory budget for loading the files."
            if (
                need_gpu <= gpu_budget
                and need_host + (need_gpu if unified else 0) <= host_budget
            ):
                return verdict(True, "gpu", "Likely to fit", reason)
        if (
            kind == "speech"
            and (larger or not gpu_free)
            and size + max(2 * GIB, size // 2) <= host_budget
        ):
            return verdict(
                True,
                "ram",
                "Fits system memory",
                "Estimated CPU budget for speech generation.",
            )
        return verdict(
            False,
            "memory",
            "Needs more memory or a compatible GPU",
            "A recorded workflow needs more free memory, or a required reading is unavailable.",
        )
    # An initial short context still needs cache, compute buffers and a tokenizer.
    working = size + max(768 * MIB, size // 5)
    if unified:
        # The GPU and CPU share one pool. Never add their capacities together.
        return (
            verdict(
                True,
                "shared",
                "Fits shared memory",
                "Estimate for a short conversation using shared memory.",
            )
            if working <= host_budget
            else verdict(
                False,
                "memory",
                "Needs more memory",
                "The model and its working memory exceed the shared pool.",
            )
        )
    if gpu_budget >= working and host_budget >= max(512 * MIB, size // 20):
        return verdict(
            True,
            "gpu",
            "Fits graphics memory",
            "Estimated to fit with room for a short conversation.",
        )
    if working <= host_budget:
        if larger or not gpu_free or hardware.get("backend") == "cpu":
            return verdict(
                True,
                "ram",
                "Fits system memory",
                "Can use the CPU and system memory. Responses may be slower.",
            )
        return verdict(
            False,
            "ram",
            "Use system memory",
            "Turn on Include larger models to allow CPU offload.",
        )
    # Standard GGUF engines can put some layers on a discrete GPU and leave
    # others in RAM. Reserve extra host staging space while those layers load.
    staging = max(GIB, size // 12)
    if (
        larger
        and gpu_budget >= GIB
        and host_budget >= staging + GIB
        and working <= gpu_budget + host_budget - staging
    ):
        return verdict(
            True,
            "hybrid",
            "Fits with RAM and graphics memory",
            "Estimated fit with model layers shared between this GPU and system RAM.",
        )
    return verdict(
        False,
        "memory",
        "Needs more memory",
        "The model and its working memory exceed the available budget.",
    )


@lru_cache(maxsize=1)
def reference_profiles():
    rows = library.read(library.BASE.parent / "docs/reference-measurements.json")
    grouped = {}
    for row in rows.values():
        grouped.setdefault(row["model"], []).append(row)
    return grouped


def snapshot():
    return allocatable(instances())


def catalog_row(model, assets):
    required = model["required"]
    total = sum(assets[name]["size"] for name in required)
    local = [library.verified(name, assets[name]) for name in required]
    missing = sum(
        library.missing_bytes(name, assets[name])
        for name, ok in zip(required, local)
        if not ok
    )
    row = dict(
        id=model["id"],
        name=model["name"],
        kind=model["kind"],
        source="catalog",
        bytes=total,
        missing=missing,
        ready=bool(local) and all(local),
        format=model.get(
            "format", "gguf" if "llama" in model["harnesses"] else "workflow"
        ),
        gpu_only=model.get("harnesses") == ["llama-inkling"],
        downloadable=all(
            ok or assets[name].get("source") for name, ok in zip(required, local)
        ),
    )
    if model.get("format") == "strata":
        row.update(model)
        row["bytes"] = total
    asset = assets.get(model.get("model"), {})
    if asset.get("repo") and asset.get("revision"):
        row.update(repo=asset["repo"], revision=asset["revision"], file=asset.get("source"), base=model.get("base_model"))
    return row


def hub_row(item):
    return dict(
        item,
        id=item.get("id") or "",
        name=item.get("name") or item["filename"].rsplit("/", 1)[-1],
        source="hub",
        file=item["filename"],
        bytes=item.get("total_bytes", item.get("size")),
        kind="text",
        base=item.get("base_model"),
        ready=False,
    )


def local_budgets():
    grouped = {}
    for profile in library.registry():
        if profile.get("evidence") == "local-budget":
            grouped.setdefault(profile["model"], []).append(profile)
    return grouped


def fit_row(row, hw, larger, local=None):
    if row.get("format") == "strata":
        if not larger:
            return verdict(
                False,
                "tiered",
                "Include larger models",
                "Strata can use system memory and storage.",
            )
        disk = space_check(row.get("missing", row["bytes"]), hw)
        if disk:
            return disk
        from strata_runtime import discovery_fit

        if hw.get("disk_memory_backed") and hw.get("host_available_bytes") is not None:
            hw = dict(
                hw,
                host_available_bytes=max(
                    0, hw["host_available_bytes"] - row.get("missing", row["bytes"])
                ),
            )
        return discovery_fit(row, hw)
    kind = "managed" if row.get("gpu_only") else row["kind"]
    return estimate(
        row["bytes"],
        hw,
        larger=larger,
        missing=row.get("missing"),
        kind=kind,
        references=(local if local is not None else local_budgets()).get(row["id"], [])
        + reference_profiles().get(row["id"], []),
    )


def search(query, source="catalog", larger=False, *, filters=None, fit=None, limit=8):
    from hub import search as hub_search
    from library import assets

    hw = snapshot()
    if source == "hub":
        items = hub_search(query, "model", filters=filters, browse_cards=fit == "all", limit=limit)
        rows = [hub_row(row) for row in items if fit == "all" or row.get("downloadable", True)]
        pins = assets()
        local = {}
        for model in library.catalog():
            weight = model.get("model")
            if weight in pins:
                asset = pins[weight]
                local[
                    (asset["repo"].casefold(), asset.get("source"), asset["revision"])
                ] = model
        for row in rows:
            model = local.get((row["repo"].casefold(), row["file"], row["revision"]))
            if model:
                known = catalog_row(model, pins)
                row.update(
                    id=known["id"], ready=known["ready"], missing=known["missing"]
                )
    else:
        pins = assets()
        wanted = query.casefold().split()
        rows = [
            catalog_row(m, pins)
            for m in library.catalog()
            if all(
                term in (m["name"] + " " + m["id"] + " " + m["kind"]).casefold()
                for term in wanted
            )
        ]
    found = []
    budgets = local_budgets()
    for row in rows:
        check = fit_row(row, hw, larger or fit == "all", budgets)
        if not row.get("downloadable", True) and row.get("source") == "hub":
            check = verdict(False, "unsupported", "Inspection only", row["reason"])
        if fit == "gpu" and check["placement"] not in ("gpu", "shared"):
            continue
        if check["fits"] or fit == "all":
            if row.get("source") == "catalog" and not row.get("downloadable", True):
                check["reason"] = "This model requires locally prepared files."
            found.append(dict(row, **check))
    return dict(
        results=found,
        examined=len(rows),
        hardware=hw,
        message="" if found else "No matching models fit these settings.",
    )
