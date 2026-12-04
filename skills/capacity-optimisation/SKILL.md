---
name: capacity-optimisation
description: Hill-climb sustained capacity for a system that serves concurrent work. Use to measure how many desktop agents, Wayland seats, app sessions, workers, or similar workloads stay usable, find the first bottleneck, and validate improvements through controlled load tests. For dedicated local LLM serving performance, use inference-optimisation.
---

# Capacity optimisation

Find the highest sustained concurrency for a named workload, quality bar, budget and environment. Keep a reproducible recipe and distinguish hard limits, resource estimates and tested capacity.

1. Define one unit of work and an observable correct outcome. Agree on task mix, latency and correctness targets, resource reserve, run duration and paid API budget where relevant. Record defaults used for reversible exploratory tests. Inventory versions, hardware, existing load and published concurrency limits.
2. Measure idle, one worker and the current typical load. Split latency into queue, capture, provider and action stages as applicable. Collect completed correct work per minute, per-worker p95 latency, failures, CPU, memory, GPU, I/O and provider throttling. Report the sample count and time window with each percentile.
3. Bound the ceiling with the smallest applicable limit. Use measured incremental resource demand and available headroom for estimates. Include fixed slots, work rate and shared bottlenecks. State where nonlinearity makes extrapolation weak.
4. Ramp gradually, holding task mix and input rate constant per worker. At each step check that all workers complete real tasks and progress independently. Stop a failing run promptly, isolate the first failure, and bracket the highest passing level. Keep a run ledger with exact build, settings, load, timings, correctness, resource peaks and rejection reasons. Use workloads and fixtures you can reset.
5. Tune one change at a time against the measured bottleneck. Compare baseline, candidate and baseline under comparable load. Repeat surprising wins and retain changes only if they improve usable capacity or latency inside the quality and resource gates. Label any image, latency or accuracy trade-off explicitly.
6. Repeat the ramp with each accepted change. Stop at a verified hard limit, a reproducible plateau, or the authorized time or cost boundary. Soak the best result with representative work, repeat from a clean start, and record the highest passing and first failing levels. Retain commands, fixture setup, measured results and rollback instructions.
7. For risky build or resource experiments, use an isolated test session and a watchdog that can stop only benchmark-owned processes. Preserve user workloads, existing approvals and access controls. Confirm separately before replacing or restarting a live compositor with a test build.

For Cua and OpenMausBot on Hyprland, read [the desktop benchmark recipe](references/desktop-agents.md). Run `python3 scripts/hyprland-baseline.py` for a read-only seat and transport inventory.
