# Measured text inference

The original Vault ran these retrieval tests on a GeForce RTX 3090 with 25.8 GB of VRAM. Each model served one request in a 32,768-token slot. The prompt occupied 32,512 tokens, and all five models retrieved the requested marker.

| Model | KV cache | Time to first token | Decode (tokens/s) | End-to-end output (tokens/s) |
| --- | --- | ---: | ---: | ---: |
| Qwen3.5 4B | Q8_0 | 7.1 s | 103.76 | 15.30 |
| Qwen3.5 9B | Q8_0 | 9.6 s | 79.65 | 11.39 |
| Qwen3.6 35B A3B | Q4_0 | 59.7 s | 28.91 | 2.00 |
| Qwen3.8 27B | Q4_0 | 96.9 s | 4.32 | 1.01 |
| Qwen3.5 122B A10B | Q4_0 | 458.4 s | 5.01 | 0.26 |

Decode speed measures token generation after prompt processing. End-to-end output divides generated tokens by wall-clock time, including prompt processing. The difference is large for long inputs, particularly when model layers run on the CPU.

These figures describe a recorded workload with one retrieval per model. For a local profile, repeat measurements with the prompts, output lengths, concurrency and memory reserve you intend to serve. The [inference optimisation skill](../skills/inference-optimisation/SKILL.md) includes scripts for estimating a memory-bandwidth ceiling and benchmarking a local endpoint.

## All recorded profiles

The [machine-readable measurements](reference-measurements.json) cover all 159 public preset IDs. Look up an ID from `ai-vault profiles MODEL` to see its archived evidence category and recorded values. A coding task, short prompt, full-context retrieval, browser action and media generation each test a different workload. The `bounded-by-tested-profile` category records a bound inferred from a tested profile.

Memory budgets are in MiB for GPU and bytes for host RAM. Throughput is in tokens per second. Time to first token and wall time are in seconds. A missing field means the source profile did not record that metric. Register your own measured peak before relying on a preset for local capacity checks.
