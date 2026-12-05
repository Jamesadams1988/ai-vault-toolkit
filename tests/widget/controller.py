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
               file="adapter.gguf", revision="b" * 40, compatible=True, downloadable=True,
               format="gguf", base_model="example/base", bytes=1000)
engine = dict(id="llama", name="llama.cpp", available=not state.get("missing_engine"), can_optimize=True,
              optimized=state.get("optimized", False))
client = dict(id="terminal", name="Terminal chat", available=True, engine_ids=["llama"],
              configured_engines=["llama"] if state.get("configured") else [])
instance = dict(id="fixture-service", model="sample", harness="llama", active=True, ready=True)
if command in ("dashboard", "status"):
    loaded = bool(state.get("running"))
    budget = 4096 if loaded else 0
    model.update(budget_mib=4096, engine="llama", total_bytes=model["bytes"])
    if state.get("external") and not state.get("enabled"):
        model.update(kind="local", installed=True, ready=False, library_state="external", can_enable=True,
                     library_reason="A local GGUF.", files=[], enable_reason="Verify this file to enable it.")
    instance.update(usage={"decode_tps": 27.5, "active_requests": 1}, observed_mib=3072)
    cap = dict(pool="gpu", total_mib=12288, available_mib=8192-budget, reserve_mib=4096,
               used_mib=3072 if loaded else 0, budget_mib=budget, external_mib=0,
               bands=[dict(model="sample",instance=instance["id"],mib=budget)] if loaded else [])
    result = dict(models=[model], instances=[instance] if loaded else [], capacity=cap,
                  hardware={"device_name":"Test GPU","utilization":35},
                  workspaces=state.get("workspaces",[]))
elif command == "harnesses":
    result = dict(harnesses=[dict(id="llama", name="llama.cpp", installed=True, role="Inference",
                                 description="Local GGUF server", strength="Local control", tradeoff="Requires configuration",
                                 integrated=True, url="", discussion="", review="")])
elif command == "advisor" and not args:
    result = state.get("advisor", {})
elif command == "optimization-status":
    result = state.get("last_run", {})
elif command == "preview":
    mode = state.get("fit", "fits")
    result = dict(state=mode, model="sample", engine="llama", pool="gpu", limiting_pool="gpu",
                  required_mib=None if mode=="unknown" else (12288 if mode=="conflict" else 4096),
                  available_mib=8192, remaining_mib=4096 if mode=="fits" else 0,
                  shortfall_mib=4096 if mode=="conflict" else 0,
                  reason="Measure this profile." if mode=="unknown" else "")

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
elif command == "inspect-hub":
    assert args == ["--repo", remote["repo"], "--revision", remote["revision"], "--file", remote["file"]]
    result = dict(repo=remote["repo"], revision=remote["revision"], base="example/base",
                  context_length=8192, quantizations=["Q4_K_M"], preview=None)
elif command == "related-models":
    assert args == ["example/base"]
    result = dict(results=[{"repo": "example/tune"}])
elif command == "adapters":
    assert args in (["sample", "--sort", "downloads"],
                    ["--repo", remote["repo"], "--revision", remote["revision"], "--sort", "downloads"])
    result = dict(results=[adapter, dict(adapter, id="unrelated", compatible=False)])
else:
    if command == "storage":
        assert args == ["enable","sample"]
        state["enabled"] = True
    elif command == "track-optimize":
        assert args[:3] == ["sample", "--engine", "llama"] and args[-2] == "--run-id"
        state["optimized"] = True
        state["last_run"] = dict(id=args[-1], model="sample", engine="llama", stage="Finished", status="complete",
                                 events=[dict(time=time.time(), stage="Measured", message="Generation trial passed.")],
                                 result=dict(recipes=[], trials=[]), conversation=[])
    elif command == "advisor":
        state["advisor"] = {} if "--off" in args else dict(endpoint=args[args.index("--endpoint")+1], model=args[args.index("--model")+1])
    elif command == "docs":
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
    elif command in ("optimize", "run", "load"):
        assert args == ["sample", "--engine", "llama"]
        state["optimized" if command == "optimize" else "running"] = True
    elif command in ("configure", "open-client"):
        assert args == ["sample", "--engine", "llama", "--client", "terminal"]
        state["configured"] = True
    elif command == "workspace":
        action, name = (part for part in args if part != "--")
        if action == "save":
            state["workspaces"] = [{"name":name, "instances":[instance]}]
        elif action == "restore":
            state["running"] = True
        elif action == "delete":
            state["workspaces"] = []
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
