#!/usr/bin/env python3
"""Small deterministic controller for the Quickshell integration test."""
import json
import os
from pathlib import Path
import sys
import time

state_file = Path(os.environ["XDG_RUNTIME_DIR"]) / "model-state.json"
state = json.loads(state_file.read_text()) if state_file.exists() else {}
command, *args = sys.argv[1:]
model = dict(id="sample", name="Sample model", kind="text", source="catalog",
             ready=True, bytes=1000000, fit_label="Fits system memory")
remote = dict(model, id="remote", name="Remote model", source="hub", ready=False,
              repo="example/model", file="model.gguf", revision="a" * 40)
adapter = dict(id="adapter", name="Sample adapter", repo="example/adapter",
               file="adapter.gguf", revision="b" * 40)
engine = dict(id="llama", name="llama.cpp", available=not state.get("missing_engine"), can_optimize=True,
              optimized=state.get("optimized", False))
client = dict(id="terminal", name="Terminal chat", available=True, engine_ids=["llama"],
              configured_engines=["llama"] if state.get("configured") else [])
instance = dict(id="fixture-service", model="sample", harness="llama", active=True, ready=True)
if command == "status":
    result = dict(models=[model], instances=[instance] if state.get("running") else [])
elif command == "find":
    query = args[args.index("--") + 1] if "--" in args else ""
    if query == "slow":
        time.sleep(1.2)
    if query == "bad":
        print(json.dumps(dict(error="Search failed")))
        sys.exit(1)
    rows = [remote] if "hub" in args else [model]
    if "--larger" in args and "catalog" in args:
        rows.append(dict(model, id="larger", name="Larger model"))
    result = dict(results=[r for r in rows if query.casefold() in r["name"].casefold()])
elif command == "options":
    assert args == ["sample"]
    result = dict(engines=[engine], clients=[client], adapters_supported=True,
                  adapters=[dict(adapter, selected=state.get("attached", False))] if state.get("saved") else [])
elif command == "adapters":
    assert args == ["sample"]
    result = dict(results=[adapter, dict(adapter, id="unrelated", compatible=False)])
else:
    if command == "docs":
        assert args == []
    elif command == "download":
        assert args == ["--repo", remote["repo"], "--file", remote["file"], "--revision", remote["revision"]]
        time.sleep(.7)
    elif command == "add-adapter":
        assert args == ["sample", "--repo", adapter["repo"], "--file", adapter["file"], "--revision", adapter["revision"]]
        state["saved"] = True
    elif command == "use-adapter":
        assert args in (["sample", "adapter"], ["sample", "--none"])
        state["attached"] = args[1] == "adapter"
    elif command in ("optimize", "run"):
        assert args == ["sample", "--engine", "llama"]
        state["optimized" if command == "optimize" else "running"] = True
    elif command in ("configure", "open-client"):
        assert args == ["sample", "--engine", "llama", "--client", "terminal"]
        state["configured"] = True
    elif command == "stop":
        assert args == ["--instance", "fixture-service"]
        state["running"] = False
    else:
        raise ValueError(command)
    temp = state_file.with_suffix(".part")
    temp.write_text(json.dumps(state))
    temp.replace(state_file)
    result = dict(message=command + " completed")
print(json.dumps(result))
