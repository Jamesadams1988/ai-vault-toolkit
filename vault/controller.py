"""Inspect a catalog of local models and operate named inference services."""

import argparse
import json
import shutil
import subprocess
import sys
import time
import webbrowser
from pathlib import Path

import desktop_advisor
import harness_catalog
import optimization_jobs
import storage
import browser_commands
import dashboard
from engines import HARNESSES, installed
from instances import admission, instances, start, stop
from library import (
    BASE,
    DATA,
    ROOT,
    calibrate,
    catalog,
    model_by_id,
    profile_for,
    read,
    registry,
    verified,
    verify,
)
from library import (
    assets as asset_inventory,
)
from resources import RESERVE_MIB, fit, hardware

COMMANDS = [
    "storage",
    "catalog",
    "assets",
    "profiles",
    "status",
    "verify",
    "calibrate",
    "check",
    "watch",
    "start",
    "stop",
    "open",
    "results",
    "folder",
    "docs",
    "logs",
    "workflow",
    *optimization_jobs.COMMANDS,
    "desktop-default", "install-harness",
    *browser_commands.COMMANDS,
    *dashboard.COMMANDS,
]


def status(usage=False, with_dashboard=False):
    storage.initialize()
    rows = instances()
    if usage:
        from instance_usage import attach_usage

        attach_usage(rows)
    gpu, available, capacity = dashboard.sample(rows)
    gpu.update(
        reserved_mib=available["reserved_mib"],
        allocatable_mib=available.get("free_mib"),
        host_allocatable_bytes=available.get("host_available_bytes"),
        reserve_mib=RESERVE_MIB,
    )
    assets = asset_inventory()
    sizes = {}
    checked = {}
    for name, asset in assets.items():
        sizes[name] = storage.downloaded_bytes(name, asset)
        checked[name] = verified(name, asset)
    profiles = registry()
    models = []
    for model in catalog():
        choices = [
            dict(p, fit=fit(p, available))
            for p in profiles
            if p["model"] == model["id"]
        ]
        models.append(
            dict(
                model,
                profiles=choices,
                ready=all(checked[n] for n in model["required"]),
                bytes=sum(sizes[n] for n in model["required"]),
                total_bytes=sum(assets[n]["size"] for n in model["required"]),
                tested=False,
            )
        )
    for model in models:
        model.update(storage.model_location(model, model["bytes"], model["ready"]))
    external = storage.external_models()
    models.extend(external)
    local_bytes = sum(sizes.values()) + sum(row["bytes"] for row in external)
    harnesses = [
        dict(
            id=h,
            name=details[0],
            installed=installed(h)
            or (h == "llama" and installed(h, "qwen4-35b-iq2-xs")),
        )
        for h, details in HARNESSES.items()
    ]
    active = [r for r in rows if r["active"]]
    result = dict(
        commands=COMMANDS,
        models=models,
        profiles=profiles,
        harnesses=harnesses,
        hardware=gpu,
        instances=rows,
        runtime=next(
            (r for r in active if r["id"] == "primary"),
            active[0] if active else dict(active=False, ready=False),
        ),
        archive_bytes=local_bytes,
        downloaded_bytes=local_bytes,
        total_bytes=sum(a["size"] for a in assets.values()),
        verified_files=sum(checked.values()),
        total_files=len(assets),
        agents=[],
        combinations=[],
        benchmarks=[],
        task_presets=[],
        storage_location=str(storage.download_dir()),
        storage=storage.summary(),
        errors=[],
    )
    return dashboard.extend_dashboard(result, gpu, available, capacity) if with_dashboard else result


def show_local(path):
    if not path.exists():
        raise ValueError("The local directory has not been created yet")
    opener = shutil.which("xdg-open")
    if not opener:
        raise ValueError("Install xdg-open for desktop file actions")
    subprocess.Popen(
        [opener, str(path)],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return dict(message="Opened local file or directory")


def parse():
    parser = argparse.ArgumentParser(prog="ai-vault", description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    for name in ("catalog", "folder", "docs", "logs"):
        sub.add_parser(name)
    for name in ("verify", "workflow", "assets"):
        sub.add_parser(name).add_argument("model")
    sub.add_parser("profiles").add_argument("model", nargs="?")
    sub.add_parser("status").add_argument("--usage", action="store_true")
    p = sub.add_parser(
        "calibrate", help="Store a locally measured peak budget for one preset"
    )
    p.add_argument("model")
    p.add_argument("--profile", required=True)
    p.add_argument("--gpu-mib", type=int, required=True)
    p.add_argument("--host-mib", type=int)
    p = sub.add_parser("check")
    p.add_argument("model")
    p.add_argument("--profile", required=True)
    p.add_argument("--reuse", metavar="INSTANCE")
    p = sub.add_parser("watch")
    p.add_argument("--once", action="store_true")
    p.add_argument("--interval", type=float, default=1.0)
    p = sub.add_parser("start")
    p.add_argument("model")
    p.add_argument("harness", choices=HARNESSES)
    p.add_argument("context", type=int, nargs="?")
    p.add_argument("--sessions", type=int, default=1)
    p.add_argument("--profile")
    p.add_argument("--instance")
    p.add_argument("--add", action="store_true")
    sub.add_parser("stop").add_argument("--instance")
    p = sub.add_parser("open")
    p.add_argument("harness", choices=HARNESSES)
    p.add_argument("--instance")
    p = sub.add_parser("results")
    p.add_argument(
        "--output", type=Path, help="Write the HTML report without opening a browser"
    )
    storage.arguments(sub)
    dashboard.add_arguments(sub)
    sub.add_parser("desktop-default")
    sub.add_parser("install-harness").add_argument("harness")
    optimization_jobs.add_arguments(sub)
    browser_commands.add_arguments(sub)
    return parser.parse_args()


def main(args):
    action = args.action
    if action == "storage":
        return storage.update(args)
    if action == "dashboard":
        return status(args.usage, with_dashboard=True)
    if action in dashboard.COMMANDS:
        return dashboard.run(args)
    if action == "desktop-default":
        return desktop_advisor.discover()
    if action == "install-harness":
        return harness_catalog.install(args.harness)
    if action in optimization_jobs.COMMANDS:
        return optimization_jobs.run(args)
    if action in browser_commands.COMMANDS:
        return browser_commands.run(args)
    if action == "catalog":
        return dict(models=catalog())
    if action == "assets":
        files = asset_inventory()
        return {n: files[n] for n in model_by_id(args.model)["required"]}
    if action == "workflow":
        model = model_by_id(args.model)
        if "comfy" not in model["harnesses"]:
            raise ValueError("This model does not use a ComfyUI workflow")
        return read(DATA / "workflows" / (model["id"] + ".json"))
    if action == "profiles":
        if args.model:
            model_by_id(args.model)
        return dict(
            profiles=[
                p for p in registry() if not args.model or p["model"] == args.model
            ]
        )
    if action == "verify":
        return verify(args.model)
    if action == "calibrate":
        return calibrate(args.model, args.profile, args.gpu_mib, args.host_mib)
    if action == "check":
        return admission(
            args.model, profile_for(args.model, args.profile), instances(), args.reuse
        )
    if action == "watch":
        if not 0.05 <= args.interval <= 3600:
            raise ValueError("Choose an interval of 0.05 to 3600 seconds")
        while True:
            info = hardware()
            free = info.get("free_mib")
            info.update(
                reserve_mib=RESERVE_MIB, fits=free is not None and free >= RESERVE_MIB
            )
            if args.once or not info["fits"]:
                return info
            print(json.dumps(info), flush=True)
            time.sleep(args.interval)
    if action == "status":
        return status(args.usage)
    if action == "start":
        return start(args)
    if action == "stop":
        return stop(args.instance)
    if action == "open":
        for row in instances():
            if (
                row["ready"]
                and row["harness"] == args.harness
                and (not args.instance or row["id"] == args.instance)
            ):
                if webbrowser.open(row["url"]):
                    return dict(message="Opened local engine")
                raise ValueError("No desktop browser available")
        raise ValueError("No matching ready local instance")
    if action == "results":
        from results_page import generate

        path = generate(args.output, status())
        if args.output:
            return dict(message="Wrote report", path=str(path))
        return show_local(path)
    return show_local(
        {"docs": BASE / "README.md", "folder": storage.download_dir(), "logs": ROOT / "logs"}[action]
    )


if __name__ == "__main__":
    try:
        result = main(parse())
        print(json.dumps(result, ensure_ascii=False))
        sys.exit(1 if result.get("fits") is False or result.get("error") else 0)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps({"error": str(error), "code": "operation_failed"}))
        sys.exit(1)
    except KeyboardInterrupt:
        sys.exit(130)
