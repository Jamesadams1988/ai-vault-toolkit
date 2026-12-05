"""Record progress from real optimization trials and an optional local advisor."""

from contextvars import ContextVar
import json
import os
import re
import time
from http.client import HTTPException
from pathlib import Path
from urllib.parse import urlsplit

import library
from atomic_files import write_json

COMMANDS = ("track-optimize", "optimization-status", "advisor", "harnesses")
_current = ContextVar("optimization_run", default=None)


def add_arguments(sub):
    run = sub.add_parser("track-optimize")
    run.add_argument("model")
    run.add_argument("--engine", default="auto")
    run.add_argument("--context", type=int, default=2048)
    run.add_argument("--timeout", type=int, default=120)
    run.add_argument("--run-id", required=True)
    sub.add_parser("optimization-status").add_argument("id", nargs="?", default="latest")
    advisor = sub.add_parser("advisor")
    advisor.add_argument("--endpoint")
    advisor.add_argument("--model")
    advisor.add_argument("--off", action="store_true")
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
    if args is not None and (args.off or args.model is not None or args.endpoint is not None):
        if args.off:
            data = {}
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
    current["events"].append(dict(time=time.time(), stage=stage, message=message, **details))
    write_json(run_path(current["id"]), current)


def explain(outcome):
    from recipe_trials import request

    current = _current.get()
    advisor = advisor_config()
    if not advisor:
        return
    trials = [dict(engine=t["engine"], status=t["status"], speed=(t.get("measurement") or {}).get("tokens_per_second"),
                   context=(t.get("profile") or {}).get("context")) for t in outcome.get("trials", [])]
    prompt = "Explain these local inference benchmark results in two sentences. Use only the measurements given. " + json.dumps(trials)
    current["conversation"] = [dict(role="user", text=prompt)]
    progress("Advisor", "Asking " + advisor["model"] + " to summarize the recorded trials.")
    try:
        data = request(endpoint_port(advisor["endpoint"]), "/v1/chat/completions",
                       dict(model=advisor["model"], messages=[dict(role="user", content=prompt)],
                            max_tokens=350, stream=False), timeout=40)
        reply = data["choices"][0]["message"]["content"]
        if not isinstance(reply, str) or not reply.strip():
            raise ValueError("The advisor returned no text.")
        current["conversation"].append(dict(role="assistant", model=advisor["model"], text=reply.strip()[:12000]))
    except (OSError, HTTPException, ValueError, KeyError, IndexError, TypeError) as error:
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
        result = recipes.optimize(args.model, args.engine, args.context, args.timeout)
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
