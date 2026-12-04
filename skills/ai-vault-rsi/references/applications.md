# AI Vault workloads

## Chat and reasoning

Use the skill for the intended model. The Vault includes Qwen 4B, 9B, 27B, 35B, 122B, and Inkling. Try a prompt, reasoning effort, or output-budget change on paired short and multi-step prompts with known answers. Require a correct, finished answer and separate reasoning when requested. Track time to first visible answer, visible answer tokens per second, total decode, and cap hits. Inkling has spent entire capped coding requests on reasoning.

## Coding and tool use

Pick the model and profile for the workload. Qwen 9B and 27B are starting options. Use the same harness and a fresh copy of each fixture. Compare the prompt, tool schema, or response budget one at a time. Check hidden tests, actual file edits, and an unchanged unrelated file. For a tool round trip, validate arguments and require the final answer to reproduce a fresh receipt returned by the tool. Track elapsed time, tool calls, and retries. When the workload requires concurrency and long context, run every requested session simultaneously at the intended occupied context. Record per-session latency and success alongside aggregate throughput. Inkling's native tool qualification needed a 512-token cap after the 128-token attempt failed.

## Long context and retrieval

Vary context allocation, KV format, or retrieval depth. Hold the corpus, chunking, and insertion positions fixed. Include exact labels at multiple depths, conflicting passages, and questions with no answer in the corpus. Check all labels, cited source spans, and appropriate abstention. Measure server-reported occupied and cached tokens, cold and warm first-token latency, and decode speed. Inkling allocated its native 1M context. Its near-limit retrieval became repetitive and failed.

## Vision and image generation

For recognition, pair the same question with different images whose expected answers differ. The Inkling qualification used two color-and-shape fixtures. For generation with `ai-vault-z-image`, hold seeds and prompts fixed when comparing sampler, steps, or resolution. Check successful decoding, requested dimensions, visible attributes, and human-reviewed artifacts before scoring render time and peak VRAM.

## Video

Use `ai-vault-wan22-5b`, `ai-vault-wan22-gguf`, `ai-vault-wan22-uncensored`, or `ai-vault-minimax-h3-q4`. Hold first and last frames, prompt, and seed fixed when changing the sampler or step count. Decode the full clip, check duration and frame rate, inspect intermediate frames for jumps and identity drift, and verify requested audio. Record wall time, seconds per output second, and peak VRAM. Measure a new duration or resolution before claiming it fits.

## Music and sound effects

Use `ai-vault-ace15-turbo` or `ai-vault-ace15-xl` for music and `ai-vault-stable-audio` for effects. Match seeds, intended duration, and source text. Keep Stable Audio conditioning and latent durations aligned. Check playback, silence, clipping, tempo or event timing, and prompt fit. Track generation time per second of audio and peak VRAM.

## Speech

Use `ai-vault-chatterbox`. Test text normalization or segment boundaries with fixed scripts that include numbers, punctuation, and difficult names. Check WAV decode, intelligibility, pauses, voice consistency when requested, and clipped boundaries. With reliable transcription, use the same transcriber and normalization to compare word error rate. Keep the 4,000-character per-job limit and original watermark. Measure cold synthesis time, warm time, and wall seconds per audio second.

## Browser control

Use `ai-vault-northcua-nano` on a disposable Playwright fixture with identical starting state. Vary the instruction or step budget. Require the server-side receipt and verify cleanup. Track action rounds, tool errors, and wall time. The verified task was an isolated form, and native Hyprland control remains unverified.

## Model routing and lifecycle

Compare routes on the same tasks and requested modalities. Measure end-to-end success, total latency including startup, and minimum free VRAM. Check the exact profile through `ai-vault-runbook`, confirm a compatible reused instance, and release only task-owned services. Treat a reserve denial as a routing outcome. Verify fallback with a fixture where the first choice cannot satisfy a real capability or resource requirement.
