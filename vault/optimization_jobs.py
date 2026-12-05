"""Record progress from real optimization trials and an optional local advisor."""

from contextvars import ContextVar
import json
import os
import re
import subprocess
import time
from http.client import HTTPException
from pathlib import Path
from urllib.parse import urlsplit

import library
from atomic_files import write_json

COMMANDS = ("optimization-plan", "track-optimize", "optimization-status", "advisor", "harnesses")
_current = ContextVar("optimization_run", default=None)


def add_arguments(sub):
    run = sub.add_parser("track-optimize")
    run.add_argument("model")
    run.add_argument("--engine", default="auto")
    run.add_argument("--context", type=int, default=2048)
    run.add_argument("--sessions", type=int, default=1)
    run.add_argument("--candidate", action="append")
    plan = sub.add_parser("optimization-plan")
    plan.add_argument("model")
    plan.add_argument("--engine", default="auto")
    plan.add_argument("--context", type=int, default=2048)
    plan.add_argument("--sessions", type=int, default=1)
    run.add_argument("--timeout", type=int, default=120)
    run.add_argument("--run-id", required=True)
    sub.add_parser("optimization-status").add_argument("id", nargs="?", default="latest")
    advisor = sub.add_parser("advisor")
    advisor.add_argument("--endpoint")
    advisor.add_argument("--model")
    advisor.add_argument("--off", action="store_true")
    advisor.add_argument("--omarchy", action="store_true")
    sub.add_parser("harnesses")


def endpoint_port(endpoint):
    parsed = urlsplit(endpoint)
    if (parsed.scheme != "http" or parsed.hostname not in {"localhost", "127.0.0.1"}
            or parsed.username or parsed.password or parsed.query or parsed.fragment
            or parsed.path.rstrip("/") not in {"", "/v1"}):
        raise ValueError("Choose a local HTTP endpoint, for example http://127.0.0.1:8088/v1.")
    return parsed.port or 80


def advisor_config(args=None):
    path = library.STATE / "advisor.json"
    if args is not None and (args.off or getattr(args, "omarchy", False) or args.model is not None or args.endpoint is not None):
        if args.off:
            data = {}
        elif getattr(args, "omarchy", False):
            from desktop_advisor import discover
            desktop = discover()
            if not desktop["available"]:
                raise ValueError(desktop["reason"])
            data = {"source":"omarchy"}
        else:
            endpoint_port(args.endpoint or "")
            model = (args.model or "").strip()
            if not model or len(model) > 250 or any(ord(c) < 32 for c in model):
                raise ValueError("Enter the model ID accepted by the local endpoint.")
            data = dict(endpoint=args.endpoint.strip().rstrip("/"), model=model)
        write_json(path, data)
    return library.read(path) if path.is_file() else {}


def run_dir():
    return library.STATE / "optimization-runs"


def run_path(identity):
    if not re.fullmatch(r"[a-zA-Z0-9-]{8,64}", identity):
        raise ValueError("Invalid optimization run ID")
    return run_dir() / identity / "progress.json"


def progress(stage, message, **details):
    current = _current.get()
    if current is None:
        return
    current["stage"] = stage
    if stage == "Plan":
        current["loops_total"] = details["loops_total"]
        current["ceiling"] = details["ceiling"]
    if stage == "Benchmark":
        current.setdefault("comparisons", []).append(dict(details, status="running"))
    if stage in ("Measured", "Trial failed") and current.get("comparisons") and "loop" in details:
        row = current["comparisons"][-1]
        row.update(status="passed" if stage == "Measured" else "failed", measurement=details.get("measurement"), note=message)
    current["events"].append(dict(time=time.time(), stage=stage, message=message, **details))
    write_json(run_path(current["id"]), current)


def explain(outcome):
    advisor = advisor_config()
    if not advisor:
        return
    trials = []
    for trial in outcome.get("trials", []):
        profile, measured = trial.get("profile") or {}, trial.get("measurement") or {}
        trials.append(dict(engine=trial["engine"], status=trial["status"], context_per_session=profile.get("context"),
                           sessions=profile.get("sessions"), batch=profile.get("batch"), cpu_only=profile.get("cpu_only", False),
                           total_tokens_per_second=measured.get("tokens_per_second"), gpu_mib=measured.get("gpu_required_mib"),
                           elapsed_seconds=measured.get("elapsed_seconds")))
    prompt = "Explain the measured trade-offs between these local inference trials in two sentences. " + json.dumps(trials)
    consult(prompt, advisor)


def explain_plan(model, engine, context, sessions, candidates):
    advisor = advisor_config()
    if not advisor:
        return
    from recipes import plan
    available = plan(model, engine, context, sessions)
    chosen = [{k: c.get(k) for k in ("label", "engine", "context", "sessions")}
              for c in available["candidates"] if c["id"] in candidates]
    params = dict(model=model, engine=engine, context_per_session=context, sessions=sessions, candidates=chosen)
    consult("Explain in two short sentences what this A/B trial will compare. It has not run yet. "
            "Use only these settings: " + json.dumps(params), advisor)


def consult(prompt, advisor):
    from recipe_trials import request
    from desktop_advisor import complete, discover
    current = _current.get()
    desktop = discover() if advisor.get("source") == "omarchy" else {}
    name = desktop.get("model") or desktop.get("name") or advisor.get("model") or "Omarchy default"
    current["conversation"].append(dict(role="user", text=prompt))
    progress("Advisor", "Asking " + name + " about this comparison.")
    try:
        if advisor.get("source") == "omarchy":
            reply = complete(prompt, desktop)
        else:
            data = request(endpoint_port(advisor["endpoint"]), "/v1/chat/completions",
                           dict(model=name, messages=[dict(role="user", content=prompt)],
                                max_tokens=350, stream=False), timeout=40)
            reply = data["choices"][0]["message"]["content"]
        if not isinstance(reply, str) or not reply.strip():
            raise ValueError("The advisor returned no text.")
        current["conversation"].append(dict(role="assistant", model=name, text=reply.strip()[:12000]))
        write_json(run_path(current["id"]), current)
    except (OSError, HTTPException, ValueError, KeyError, IndexError, TypeError, subprocess.SubprocessError) as error:
        progress("Advisor", "Advisor unavailable: " + str(error)[:400])


def process_stamp(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19]
    except (OSError, IndexError):
        return None


def track(args):
    import recipes

    path = run_path(args.run_id)
    path.parent.mkdir(parents=True, mode=0o700, exist_ok=False)
    data = dict(id=args.run_id, model=args.model, engine=args.engine, status="running", events=[],
                conversation=[], pid=os.getpid(), stamp=process_stamp(os.getpid()))
    token = _current.set(data)
    try:
        progress("Preflight", "Checking the engine, model files and available memory.")
        write_json(run_dir() / "latest.json", {"id": args.run_id})
        if getattr(args, "candidate", None):
            explain_plan(args.model, args.engine, args.context, args.sessions, args.candidate)
        result = recipes.optimize(args.model, args.engine, args.context, args.timeout,
                                  getattr(args, "sessions", 1), getattr(args, "candidate", None))
        explain(result)
        data["status"] = "failed" if result.get("error") else "complete"
        data["result"] = result
        progress("Finished", result.get("error") or "Saved the best measured recipe for each successful engine.")
        return result
    except Exception as error:
        data["status"] = "failed"
        progress("Failed", str(error)[:1800])
        raise
    finally:
        _current.reset(token)


def run(args):
    if args.action == "optimization-plan":
        from recipes import plan
        return plan(args.model, args.engine, args.context, args.sessions)
    if args.action == "track-optimize":
        return track(args)
    if args.action == "harnesses":
        from harness_catalog import entries
        return dict(harnesses=entries())
    if args.action == "advisor":
        return advisor_config(args)
    identity = args.id
    if identity == "latest":
        latest = run_dir() / "latest.json"
        if not latest.is_file():
            return {}
        identity = library.read(latest)["id"]
    path = run_path(identity)
    if not path.is_file():
        return {}
    data = library.read(path)
    if data["status"] == "running" and process_stamp(data["pid"]) != data["stamp"]:
        data.update(status="interrupted", stage="Interrupted")
    return data
