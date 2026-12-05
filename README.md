# AI Vault Toolkit

Find an AI model that fits your computer, download it, and use it locally. The Vault includes an Omarchy desktop panel and a Linux command-line tool.

![AI Vault Capacity panel with three running instances, a banded GPU memory cylinder and a saved workspace](docs/preview.png)

*The native Omarchy panel with a sample workspace. The installed panel reads its models, budgets and telemetry from your controller.* [Live panel during a two-model CUDA run](docs/live-preview.png) · [Eight screens from the native interface](docs/interface-gallery.jpg)

## Use the panel

- **Capacity** shows the selected device, budgets of running instances, protected headroom and room for another load. Drag a downloaded model onto the cylinder or select it from the list. Review the before-and-after preview, then choose **Load model**. If the budget is unknown, open its configuration to measure it. If space is short, review instances to unload or select a smaller measured profile. Click an occupied band to inspect that instance. Save a named workspace to restore its models and profiles together.
- **Live** charts measured memory and engine-reported throughput, with request counts and a recent event timeline. Unsupported readings are labeled. Each model keeps its color across the dashboard.
- **Find** searches the Vault catalog or Hugging Face for files that fit local memory and storage. **Include larger models** includes eligible RAM and Strata placements. Choose **Download** to fetch the selected files.
- **My models** shows downloads, running instances, installed engines, and measured configurations. **Auto optimize** tests settings on this computer and saves successful results. Review the winning recipe, set up an available chat app, or preview a new load.
- **Add-ons** finds compatible LoRAs for a downloaded base model. Attach an adapter and remeasure the combined configuration before loading.
- **Settings** changes the theme, model colors, glow, motion, density and capacity labels. Choose a cylinder or stacked bar, or reorder and hide widgets on Live. **Compact** switches to a small desktop-bar panel with available memory and instance shortcuts.

The panel uses decimal GB (one billion bytes) for memory capacity, runtime budgets and protected headroom. On-disk file sizes also use decimal units. The device view follows the selected GPU, system RAM or shared memory pool. The chart retains up to five minutes of samples in the current panel session.

The finder estimates what will fit. Auto optimize measures a short workload on your computer. Longer conversations, several users, and larger images can need more memory. [How fitting and optimization work](vault/README.md)

## Try it from a terminal

Run these commands from a checkout on Linux with Python 3.11 or later. Searching the built-in catalog works offline. Hugging Face search needs an internet connection.

```sh
./vault/ai-vault find
./vault/ai-vault find qwen --source hub
./vault/ai-vault find strata --source hub --larger
```

The built-in catalog includes 18 models and eight ComfyUI workflows. Install an engine for the models you want to run. The runtime guide covers llama.cpp, Ollama, Strata, media engines, LoRA formats, and hardware support. [Setup and commands](vault/README.md) · [Recorded benchmark results](docs/performance.md)

## Agent skills

| Start here | What it covers |
| --- | --- |
| [Vault runbook](skills/ai-vault-runbook/SKILL.md) | Select a model and profile, check memory, start a named instance and inspect its output. |
| [Model and workflow customization](skills/ai-vault-rsi/SKILL.md) | Compare changes to a checkpoint, adapter, inference setting or generation workflow against an incumbent. |
| [Inference optimisation](skills/inference-optimisation/SKILL.md) | Measure throughput, first-token latency, context capacity and memory use. |
| [Capacity optimisation](skills/capacity-optimisation/SKILL.md) | Load-test a pool of workers, agents or desktop sessions and find its first bottleneck. |

The [skills directory](skills/) also includes 16 model-specific guides. To use them with Codex, copy the desired skill directories into `${CODEX_HOME:-$HOME/.codex}/skills/`. For example, the following installs the shared runbook and Qwen3.5 4B guide. Start a new session and invoke `$ai-vault-qwen35-4b`.

```sh
skill_dir="${CODEX_HOME:-$HOME/.codex}/skills"
mkdir -p "$skill_dir"
cp -Ri skills/ai-vault-runbook skills/ai-vault-qwen35-4b "$skill_dir/"
export PATH="$PWD/vault:$PATH"
```

## Omarchy bar plugin

From the repository root on an Omarchy desktop, install the widget and point it at this checkout.

```sh
plugin_dir="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/local.ai-vault"
mkdir -p "$plugin_dir"
cp -Ri plugin/. "$plugin_dir/"
omarchy plugin enable local.ai-vault
omarchy bar set local.ai-vault controller "$PWD/vault/ai-vault"
```

Open **AV** on the bar. **Capacity** is the starting view. Open **Find** for your first download.
