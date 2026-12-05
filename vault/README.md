# AI Vault controller

Explore 18 models for text, speech, images, video, music and computer vision. The catalog includes 159 saved inference configurations and eight ComfyUI API workflows. Python 3.11 or newer can inspect the catalog, workflows and launch settings on Linux without downloading models. Use a Linux user systemd manager to run a service. The finder can use system RAM on CPU-only machines and can query graphics memory using NVIDIA telemetry, Vulkan heap budgets or AMD kernel counters. Hardware detection and compatible engines determine which choices appear.

## Capacity dashboard and workspaces

`ai-vault dashboard --usage` returns a capacity snapshot, model library, running instances, saved workspaces and the counters the engines expose. Omit `--usage` to skip scraping serving endpoints. On a discrete GPU the panel keeps the 4.3 GB GPU reserve visible. CPU and shared-memory views account for system RAM separately. Other processes and outstanding reservations can reduce the amount available to another model.

```sh
ai-vault preview MODEL --engine llama
ai-vault load MODEL --engine llama
ai-vault workspace save 'Code and voice'
ai-vault workspace list
ai-vault workspace restore 'Code and voice'
```

`preview` reports a measured fit, a shortfall, or the need for a fit check. Supply `--profile ID` to preview or load a particular measured configuration. Each new load rechecks capacity and creates a named instance. Workspace restoration checks device identity, profiles and combined capacity, preserves existing compatible instances, and reports which new services are starting. Read `dashboard` again to check readiness. Use `stop --instance NAME` to unload an instance or `workspace delete NAME` to remove a saved definition.

## Find, download and run

`find` checks available memory, existing Vault reservations and storage in the selected download folder. For ordinary GGUF text models it estimates a short-context working set from weight size and room for cache and runtime buffers. GPU and system RAM are separate budgets. Integrated GPUs share RAM with the CPU. On machines without usable graphics telemetry, standalone GGUF models can still qualify for CPU inference. Linux cgroup RAM limits count toward the available budget. `AI_VAULT_BACKEND=cpu` explicitly selects the CPU path.

```sh
./vault/ai-vault find qwen
./vault/ai-vault find qwen --source hub --larger
./vault/ai-vault download qwen35-4b
./vault/ai-vault options qwen35-4b
./vault/ai-vault optimize qwen35-4b --engine llama
./vault/ai-vault run qwen35-4b --engine llama
./vault/ai-vault configure qwen35-4b --engine llama --client terminal
./vault/ai-vault client qwen35-4b --engine llama --client terminal
```

For a Hub model, pass the `repo`, `file` and `revision` from a search result to `download --repo REPO --file FILE --revision REVISION`. Use the returned model ID in later commands. Downloads check the pinned revision, file size and SHA-256. The **Include larger models** setting admits supported memory offload and tiered storage. CPU-only inference needs room in system memory. For a discrete GPU, the finder can also estimate a split between GPU layers and CPU layers, leaving extra RAM for loading. Media results use recorded workload budgets as a starting estimate.

**Auto optimize** starts temporary local engine instances and runs a trial with each candidate setting. For text models the trial warms the engine, then measures a short generation. It saves the fastest successful candidate per engine, with the measured memory use. `--context` sets the trial context and `--timeout` limits each trial. Use `--engine auto` to test the eligible installed engines. The saved recipe is specific to the model assets, adapter, runtime and hardware. The inference and capacity skills cover testing your intended prompt lengths and concurrency.

**Chat apps.** Terminal chat comes with the Vault. The panel also detects Pi, OpenCode and Aider and offers setup for compatible text engines. Existing Vault installations of Pi and OpenCode are also detected. To supply another executable outside PATH, use `AI_VAULT_PI`, `AI_VAULT_OPENCODE` or `AI_VAULT_AIDER`. Each configured launcher lives under the Vault’s private state directory. It resolves the current local service URL and model alias when opened. `ai-vault stop --instance NAME` stops a named service.

### Existing libraries and progress

Use **Settings → Storage** or the commands below to connect an existing model library in place. Changing the download folder affects future downloads. Cleanup on unload is opt-in and limited to the instance's managed scratch space.

```sh
ai-vault storage add-library /path/to/model-library
ai-vault storage set-downloads /path/to/new-downloads
ai-vault storage rescan
ai-vault storage enable EXTERNAL_MODEL_ID
ai-vault storage enable MODEL_ID
ai-vault storage cleanup-on-unload on
ai-vault harnesses
```

For archives containing benchmarks made on this computer, pass `--local-measurements` to `storage add-library`. Imported results are tied to the selected hardware and exact recipe. Files from other local libraries also appear in My models. For a supported single-file GGUF chat model, choose **Enable in Vault**. Vault verifies its contents in place and can then measure a recipe using **Auto optimize**. Changing the file invalidates the verification. Other formats stay visible with their compatibility status.

A connected standalone GGUF chat model can be enabled in place. The controller checks its header, records a SHA-256 digest and offers local optimization. Other file types remain visible in the library.

Use `optimization-plan MODEL --engine llama --context 4096 --sessions 2` for eligible comparisons and candidate IDs. Pass the desired IDs as repeated `--candidate ID` options to `track-optimize`, along with the same model, engine, sessions, context and a unique `--run-id`. Inspect progress with `optimization-status latest`. Multi-session llama.cpp trials verify overlapping serving slots and report total throughput. Hardware rooflines describe ideal single-stream bandwidth on supported models. Unmeasured alternatives require a successful trial before launch.

**Settings → Default LLM** can follow Omarchy’s supported desktop agent or a local OpenAI-compatible endpoint. With an advisor enabled, the planned comparison and resulting measurements are sent to the selected provider and the conversation appears in the run. The benchmark controller executes the selected configurations and measures them locally.

**Settings → Harnesses** offers native installation for listed packages available through the host’s Arch package manager. Installation opens a terminal with a package review and the usual system authentication. Other tools link to the publisher’s setup instructions.

## Strata and other text engines

| Engine | Model choice and setup |
| --- | --- |
| llama.cpp | Install a compatible build or use a previously packaged Vault runtime. Set `AI_VAULT_LLAMA_SERVER` to select another binary. [llama.cpp releases](https://github.com/ggml-org/llama.cpp/releases) The Vault can test CPU and available GPU settings. This engine supports the LoRA add-on flow. |
| Ollama | Install Ollama or set `AI_VAULT_OLLAMA` to its binary. [Ollama downloads](https://ollama.com/download) The Vault imports a verified single-file GGUF into a private Ollama store and runs a loopback service with the measured settings. Allow room for this import. |
| Strata | Search for **Strata** on Hugging Face with **Include larger models** enabled. This integration supports the publisher’s Qwen4 35B Compact, Balanced and Ultra text packs on compatible Linux CUDA/HIP hardware. Each download includes its PLE table and tokenizer. Install Strata Terminal and the Qwen4 engine. Use `AI_VAULT_STRATA`, `AI_VAULT_STRATA_DIR` or `AI_VAULT_STRATA_ENGINE` for custom paths. |

Strata placement depends on the pack and backend. The finder checks GPU and system RAM headroom plus the full download size. Its CUDA path can stream experts from storage. Use an SSD for disk streaming. [Strata](https://github.com/Niko1221/Strata) · [Publisher’s Qwen4 packs](https://huggingface.co/strata-engine/Qwen4-35B-A3B-Strata)

## LoRA add-ons

A LoRA changes how a base model behaves. Choose **LoRA adapters** from a model in Find, or manage adapters from a downloaded GGUF model or run `ai-vault adapters MODEL QUERY`. The browser checks the publisher’s declared base model. Choose a file and immutable revision from the results.

```sh
./vault/ai-vault add-adapter MODEL --repo REPO --file FILE --revision REVISION
./vault/ai-vault use-adapter MODEL ADAPTER_ID
./vault/ai-vault optimize MODEL --engine llama
./vault/ai-vault use-adapter MODEL --none
```

GGUF LoRAs attach directly to llama.cpp. Conventional PEFT LoRAs in safetensors format can use a locally installed llama.cpp converter. Set `AI_VAULT_LORA_CONVERTER` to `convert_lora_to_gguf.py` and `AI_VAULT_LORA_PYTHON` to a Python environment with its dependencies. Conversion uses pinned inputs and verifies the resulting GGUF. The browser gives a reason when the base, format or local tools are unsuitable. [Hugging Face model relationships](https://huggingface.co/docs/hub/model-cards) · [llama.cpp converter](https://github.com/ggml-org/llama.cpp/blob/master/convert_lora_to_gguf.py)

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

Device selection defaults to index 0. Set `AI_VAULT_GPU` to a numeric index on the selected backend. The Vault checks a single device’s free memory and binds its services to loopback. Library paths needed by your engine can be supplied using `LD_LIBRARY_PATH`.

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

The controller persists measured budgets in `$AI_VAULT_ROOT/manifests/profiles.json`. Each GPU launch requires 4096 MiB beyond its registered requirement after accounting for reservations from active instances. A host budget adds a 2.1 GB host reserve. The CPU-only template requires a zero GPU budget and a positive host budget. Use `ai-vault watch` for live GPU sampling, or `ai-vault watch --once` for one reading. A failed fit, unavailable GPU telemetry for a GPU-backed launch, and a sampled GPU reserve violation return a nonzero status.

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

The suite covers memory placement, model selection, verified transfers, adapters, engine settings, chat client setup, and the original Vault workflows. On Omarchy with Quickshell, Sway and wtype, run `python3 tests/widget/test_widget.py -v` for the isolated desktop interaction test.

For this release, local inference checks exercised llama.cpp on CPU and CUDA, Ollama on CPU, and the complete Qwen4 35B Compact pack on the released Strata CUDA engine. Each engine generated text after the saved recipe was reopened. The LoRA check converted a PEFT adapter, attached it to Qwen3 0.6B, and generated text. Integrated and discrete memory layouts were also checked with simulated resource budgets. These host-specific trials are a starting point for your own measurements.
