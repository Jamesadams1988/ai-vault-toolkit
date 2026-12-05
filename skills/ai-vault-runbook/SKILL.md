---
name: ai-vault-runbook
description: Use when selecting an AI Vault model, checking a local serving profile, reserving GPU memory or operating a named inference service.
---

# AI Vault operations

Use the toolkit's `ai-vault` launcher. The original companion helper also accepts `python3 scripts/vram.py status`, `check` and `watch` from this skill directory. Open the repository setup guide when the command is absent, the archive is empty or a harness needs configuration. Set `AI_VAULT_ROOT` to the local data directory. Model weights, engine binaries and measured operating budgets belong to that installation.

## Select a profile

1. Run `ai-vault status` for current GPU telemetry and named services. Use `ai-vault profiles MODEL` to inspect presets. Match the desired workload's engine, quantization, context per session and concurrency. For media also match dimensions, frames or duration, steps, reference inputs and batch size.
2. Compare the reference recipe with local evidence for the same configuration. The model cards report incremental GPU measurements from a separate machine. Only use a locally calibrated budget for admission. Include CPU offload and host cache requirements. Record the observed peak and the test settings. Register the result with `ai-vault calibrate MODEL --profile PROFILE --gpu-mib GPU_MIB`, adding `--host-mib HOST_MIB` when applicable.
3. Run `ai-vault check MODEL --profile PROFILE` immediately before launch. The default 4.3 GB reserve is separate from the job budget. A running service may reserve memory beyond its currently resident allocations. When reusing a compatible ready service, add `--reuse INSTANCE` to the check. For ComfyUI, inspect the queue before reusing the server.
4. Start a task-owned instance with `ai-vault start MODEL HARNESS --profile PROFILE --instance NAME`. Choose an unused name, wait for its ready status and read its loopback URL. Run `ai-vault watch` in another terminal during startup and inference. If available memory drops below the reserve or telemetry disappears, interrupt the task-owned workload and check the current state.
5. Inspect the actual result before stopping an instance. Use `ai-vault stop --instance NAME` only for a service started for this task. An instance you reused retains its existing lifecycle.

## ComfyUI

Export the model's API graph through `ai-vault workflow MODEL` where available. Save it under a fresh filename. Match model and encoder filenames to the installed nodes and weights. Look up exact inputs in `GET /object_info/NODE`. For image-conditioned tasks, upload a local source image to the server and use its returned filename. Record the seed and settings with the output.

With `BASE` set to the ready instance URL and the edited API graph saved as `prompt.json`, submit a single job:

```sh
curl -fsS "$BASE/queue"
jq -n --slurpfile graph prompt.json '{prompt: $graph[0]}' |
  curl -fsS -X POST "$BASE/prompt" -H 'Content-Type: application/json' --data-binary @-
```

Poll `GET /history/PROMPT_ID` with the returned prompt ID. Inspect completion and node errors, then retrieve the reported filename, subfolder and type via `GET /view`. On an idle, task-owned server, posting `{"unload_models":true,"free_memory":true}` to `/free` releases cached weights while leaving the UI running. The `/interrupt` endpoint acts on the currently active job, so verify its owner first.

Verify image dimensions with `identify`. For video or audio, inspect duration, streams and sample/frame rate and decode the entire file before reporting success.

```sh
ffprobe -v error -show_streams -show_format -of json "$OUTPUT"
ffmpeg -v error -i "$OUTPUT" -f null -
```

## Text and coding

Check the model ID at `GET /v1/models` and run a short `POST /v1/chat/completions` request at the ready URL. A coding client supplies its own tool executor. Verify a file edit and a tool-result round trip in its intended workspace before claiming coding support. For long context, check actual occupied tokens, retrieval at depth and reply room for each session. For concurrent serving, exercise all requested sessions together.

Use [AI Vault RSI](../ai-vault-rsi/SKILL.md) to customize a prompt, graph, adapter or checkpoint and compare its output against the incumbent. For serving-speed changes use [inference optimisation](../inference-optimisation/SKILL.md). For independent desktop or browser workers, use [capacity optimisation](../capacity-optimisation/SKILL.md).
