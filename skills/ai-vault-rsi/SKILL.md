---
name: ai-vault-rsi
description: Run recursive self-improvement (RSI) experiments on AI Vault model output quality, task completion, and runtime performance. Use when improving a model, checkpoint, inference setup, or generation workflow through repeated changes and measured feedback across text, coding, retrieval, vision, image, video, audio, speech, or computer use.
---

# AI Vault recursive self-improvement

Start with the current model or workflow. Test a candidate change, keep it when the evidence supports the requested improvement, and use that accepted version as the starting point for the next round. A candidate can change the prompt, input selection, inference settings, model routing, tool workflow, adapter, or checkpoint.

## Define the experiment

1. Identify what should improve, what must still work, and the time, memory, disk, and compute budget. Reuse relevant Vault evidence. Give each baseline and candidate an identity with its model revision, quantization, engine, workflow or prompt, sampling settings, and applicable seeds. Label estimated limits separately from observations.
2. Build a small development set around actual failures and a separate set of representative promotion cases, including behaviors the baseline already handles. Use a fixed case manifest for each comparison. Keep any final test set separate from candidate selection. Treat a promotion set reused to choose later changes as development evidence for later rounds.
3. Pick the gate before running candidates. Define hard validity and correctness checks, the main quality or performance metric, and tolerable movement on other metrics. Decide which cases or categories are protected. Keep the gate and cases fixed across both runs. When a human or model judges quality, hide candidate identity where practical and record the rubric and judge. Cross-check subjective rankings with deterministic evidence.

## Improve and verify

1. Run the incumbent and a targeted candidate on the same cases, using the same inputs, hardware, tool access, and compute budgets except for the intended change. Match seeds when supported. For a coupled change, label the bundle and attribute the result to the bundle. Separate cold startup, warm execution, and output quality.
2. Grade the actual result. A timeout, truncated deliverable, or invalid artifact cannot pass a correctness gate. Score task success and resource use separately. For performance improvements, include time spent on failed attempts when reporting elapsed time per successful task. Record component timings as well. Repeat small or noisy gains with a comparable control.
3. Compare exact case IDs. Missing, duplicate, or changed IDs invalidate a paired decision. Keep failed cases in the report. Reject candidates that fail protected checks or exceed the agreed budget. Keep distinct tradeoffs as separate profiles when useful to the user.
4. Record the verdict, fixed and broken cases, timings, peak resource use, launch or workflow settings, and evidence paths. Keep the accepted revision and its predecessor reproducible. Use fresh cases to qualify the best candidate before making a broader claim. Stop at the user's stopping condition, the experiment budget, or when repeated runs provide no meaningful improvement.
5. Turn verified failures into the next candidate. Inspect the output and trace to locate the failure, then try a change such as a stronger instruction, better retrieval, a different route, a repair pass, or an adapter. A model may propose changes or critique development outputs. Use independent checks to decide which changes carry forward.

## Apply it to AI Vault

- Pick measures and existing model skills from [the application guide](references/applications.md).
- Use the [AI Vault runbook](../ai-vault-runbook/SKILL.md) for trained-model launches and its 4.3 GB VRAM reserve. Preserve the current archive, outputs, and active sessions. Use an isolated named run for changes and stop only the instances created for the experiment.
- For serving-speed tuning, use [inference optimisation](../inference-optimisation/SKILL.md). Bring its measurements into the same quality gate. Include real tool calling, occupied context, or concurrency checks when the target workflow relies on them.
- Read [the weight-editing guide](references/weight-updates.md) when a candidate modifies trained parameters or claims a weight-level improvement.
- For structured case results, use [the paired comparison helper](references/paired-results.md). Store experiment evidence with the existing Vault benchmarks. Treat evaluation and deployment as separate actions. Publish or switch a live profile only within the user's task scope.
