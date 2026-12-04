# AI Vault controller

Explore 18 models for text, speech, images, video, music and computer vision. The catalog includes 159 saved inference configurations and eight ComfyUI API workflows. Python 3.11 or newer can inspect the catalog, workflows and launch settings on Linux without downloading models. Use a Linux user systemd manager to run a service. NVIDIA GPU launches also require working `nvidia-smi` telemetry.

## Browse from the checkout

```sh
./vault/ai-vault catalog
./vault/ai-vault profiles qwen35-4b
./vault/ai-vault workflow z-image > /tmp/z-image-prompt.json
./vault/ai-vault status
./vault/ai-vault results --output /tmp/vault-inventory.html
```

The CLI emits JSON. The HTML report shows each model’s verification state and the launch budgets you registered. To make the CLI available to the desktop widget, add the checkout’s `vault` directory to your PATH or symlink its launcher into an existing PATH directory.

```sh
mkdir -p "$HOME/.local/bin"
ln -s "$PWD/vault/ai-vault" "$HOME/.local/bin/ai-vault"
```

## Stage a model

`AI_VAULT_ROOT` selects the external directory for your data. The default is `$XDG_DATA_HOME/ai-vault-toolkit`, falling back to `~/.local/share/ai-vault-toolkit`. Model files, local budgets, verification receipts, logs and generated media belong here. Keep this directory outside your Git checkout.

```sh
export AI_VAULT_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/ai-vault-toolkit"
ai-vault assets qwen35-4b
```

Each returned key is a path relative to this directory. Each value gives the model repository, pinned revision, source filename where available, byte count and SHA-256. Consult the upstream model card for license and access conditions. Use the fetch helper to preview a download, then request the model files and record their verified state.

```sh
./vault/fetch-assets qwen35-4b
./vault/fetch-assets qwen35-4b --download
ai-vault verify qwen35-4b
```

You can also stage matching files yourself, including symlinks to an existing model cache. Verification checks size and SHA-256. A change to the underlying file invalidates its receipt.

The NorthCUA model and projector are converted artifacts. Their manifest records the original repository and the hashes of the expected GGUF files. Stage matching conversions at the listed paths. The Inkling archive lists its original GGUF and projector. Its text-serving command additionally needs the native IQ2_M NInfer conversion described below.

## Configure an engine

| Harness | Setup |
|---|---|
| `llama` | Install a compatible `llama-server` on PATH or set `AI_VAULT_LLAMA_SERVER` to its executable. The original Qwen3 profiles used the b12327 interface, including `--kv-unified-per-slot`. The Qwen4 IQ2_XS and IQ3_S configurations use b12987 and build-specific speculative decoding flags. Set `AI_VAULT_QWEN4_SERVER` when using a separate binary. |
| `comfy` | Set `AI_VAULT_COMFY_DIR` to the ComfyUI source directory and `AI_VAULT_COMFY_PYTHON` to its virtual environment’s Python. Defaults are `$AI_VAULT_ROOT/runtime/ComfyUI` and `python3`. Install the nodes used by your workflow and the corresponding PyTorch backend. |
| `speech` | Set `AI_VAULT_SPEECH_PYTHON` to a Python environment with Chatterbox Turbo, Gradio and SoundFile. The default is `$AI_VAULT_ROOT/runtime/speech-venv/bin/python`. The local app uses the original model’s watermark and writes WAV files under `outputs/`. |
| `northcua` | Use a multimodal llama.cpp build with the listed NorthCUA GGUF and projector. The command serves a local vision-language endpoint. Supply a separate computer-use client for browser tasks. |
| `llama-inkling` | Set `AI_VAULT_NINFER_SERVER` to a compatible `ninfer-serve` binary and `AI_VAULT_INKLING_WEIGHTS` to the native IQ2_M dSpark conversion. Defaults are `ninfer-serve` on PATH and `$AI_VAULT_ROOT/runtime/inkling/model.ninfer`. Verify the native binary and conversion against their distributor’s checksums. |

Set `AI_VAULT_GPU` to the numeric `nvidia-smi` device index to use another GPU. The default is device 0. Processes bind to loopback and receive the selected device UUID. Library paths needed by your engine can be supplied using `LD_LIBRARY_PATH`.

## Register a budget and launch

Choose a profile with `ai-vault profiles MODEL`. The portable presets preserve the source launch configuration. A local budget is the peak additional working memory above an idle baseline for that exact model, engine, context, session count and workload. Measure it with your engine on the target machine, including load, long prefill, decode and concurrent requests or a representative generation. Include persistent host allocations and offload in the host measurement. Round peaks upward to MiB. Reference results and the optimization skills explain the source workloads. [Reference results](../docs/performance.md)

For example, after measuring a 32K Qwen 27B profile, set `PEAK_GPU_MIB` and `PEAK_HOST_MIB` to your observed values and run the following.

```sh
MODEL=qwen38-27b
PRESET=qwen38-27b-1x32768-q4_0-g55-context
ai-vault calibrate "$MODEL" --profile "$PRESET" \
  --gpu-mib "${PEAK_GPU_MIB:?set the measured GPU peak}" \
  --host-mib "${PEAK_HOST_MIB:?set the measured host peak}"
ai-vault check "$MODEL" --profile "$PRESET"
ai-vault start "$MODEL" llama --profile "$PRESET" --instance chat
ai-vault status --usage
ai-vault open llama --instance chat
ai-vault stop --instance chat
```

The controller persists measured budgets in `$AI_VAULT_ROOT/manifests/profiles.json`. Each GPU launch requires 4096 MiB beyond its registered requirement after accounting for reservations from active instances. A host budget adds a 2 GiB host reserve. The CPU-only template requires a zero GPU budget and a positive host budget. Use `ai-vault watch` for live GPU sampling, or `ai-vault watch --once` for one reading. A failed fit, unavailable GPU telemetry for a GPU-backed launch, and a sampled GPU reserve violation return a nonzero status.

`start` returns after systemd accepts the launch. Check `status` for a ready instance and use its returned URL. Runtime diagnostics appear under `$AI_VAULT_ROOT/logs/`. A unique `--instance NAME` or `--add` starts another instance. An active name is reserved until you stop it. `check --reuse NAME` can evaluate a ready matching model and preset while crediting memory already in use. Other vault roots and unrelated services can still change live memory between samples.

## Run a media workflow

`workflow MODEL` emits a ComfyUI API graph with simple example conditioning. The eight models are Z-Image, the three Wan2.2 variants, ACE-Step Turbo and XL, Stable Audio Open, and MiniMax H3. Start ComfyUI as above using the model’s measured budget and the `comfy` harness. The controller builds a model-path configuration with the expected loader aliases. Wan workflows reference `reference.png` in the ComfyUI input directory. Supply your own input image or update the `LoadImage` node.

For H3, use a ComfyUI build with the MiniMax H3 conditioning and audio/video nodes. Install the local adapter under your ComfyUI `custom_nodes` directory and set `AI_VAULT_H3_GGUF` to a separate checkout of the molbal ComfyUI-GGUF backend at revision `3ae2b682c5fdb77609171ceb66cc93f18b976ba1`. The adapter preserves native H3 text-encoder tensor names. [H3 adapter](custom_nodes/ai_vault_h3) · [GGUF backend revision](https://github.com/molbal/ComfyUI-GGUF/tree/3ae2b682c5fdb77609171ceb66cc93f18b976ba1)

The following submits a Z-Image prompt to the URL of your ready, locally managed ComfyUI instance. Use `GET /history/PROMPT_ID` to inspect completion and the output filenames.

```sh
ai-vault workflow z-image | jq '{prompt: .}' | \
  curl --fail-with-body --json @- "${COMFY_URL:?set the ready instance URL}/prompt"
```

## Tests

```sh
python3 -B -m unittest discover -s vault/tests
```

The tests exercise profile validation, launch arguments, memory reservation, model receipts, the local metrics protocol and the catalog workflows. Real generation depends on separately installed engines, model weights, and a compatible host.
