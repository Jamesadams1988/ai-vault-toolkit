# Desktop-agent capacity on Hyprland

## Baseline and ramp

- Record the running Hyprland ABI, plugin package version, reported seats, driver in use and OpenMausBot version. Count usable independent workers separately from registered seats. Recheck the limits in the exact plugin, driver and app versions before assuming seat count is tunable. For extra seats, qualify a compatible plugin, driver and app together in an isolated compositor session.
- Start with one lightweight, supported native Wayland app window per worker. Use unique test windows and synthetic data. Open the app through the same entry point the worker normally uses. Have each worker open its assigned window, click a fixture control, enter a unique marker, verify it landed in the correct app, and repeat with a fresh marker. Use fixtures that record expected and actual event order, target and timestamps. Any cross-window or physical-seat input fails the run. Use separate windows and avoid foreground fallback in this benchmark.
- First drive deterministic actions, with no inference, for a clean view of the desktop cost. Then repeat with actual OpenMausBot sessions and hosted inference if authorized. Test one and two workers on the stock setup. On a compatible expanded build, add one worker at a time around the failure point. Monitor hardware headroom and the physical seat throughout.
- Distinguish launch latency, steady-state click/type latency, capture time, model round-trip, queue depth and app-state verification. Report useful actions/minute per worker and overall, p95 cycle latency, peak resources, failures and provider rate-limit responses. Use distinct fixtures for native apps and bot browsers. A browser-only run does not exercise Hyprland seat concurrency.

## Levers to try when the measurements point to them

| Bottleneck | Candidate change | Measure the trade-off |
| --- | --- | --- |
| Plugin, driver or app slot limit | Increase supported seat count in a compatible experimental build, or schedule more bots through the existing seats | Verify slot ownership, parallel progress, focus, and clean disconnect. Queuing increases bot count without increasing simultaneous input. |
| Capture and encoding | Compare capture on demand, debounced bursts and fixed per-worker limits such as 0.5, 1 and 2 captures/s if the integration exposes the control. Use app-state signals to skip unchanged frames. | Record actual capture rate, stage latency, dropped or stale frames and task correctness. Candidate rates are test points, not product defaults. |
| Frame size and image transfer | Prefer per-window or region capture. Sweep image size and compression if supported. A seat has no screen resolution of its own. Resize the target window, crop the capture, or use a smaller output in the isolated test compositor. | Verify small text and action coordinate mapping. Count pixels and bytes per second, CPU time and observed model usage separately. |
| App rendering and startup | Compare warm windows, lightweight compatible apps and staggered launches. Keep required features and fixture results fixed. | Track launch tails, CPU/GPU peaks and per-app memory. Rendering, capture and encoding cost depend on content. |
| Provider throttling | Bound in-flight requests and use rate-aware scheduling. Prefer a compact accessibility snapshot where it preserves accuracy. | Track per-worker wait, provider errors, request and token rates, cost and correctness. |

A first capture budget is workers × captures/s × width × height pixels/s before compression. At 1920×1080 and one capture/s per worker, eight workers produce about 16.6 million pixels/s. Measure actual pipeline cost and how early cropping is applied. Separate the observed bound for that workload from the number the machine could support for a lighter workload.
