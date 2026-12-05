# AI Vault Toolkit

Find an AI model that fits your computer, download it, and use it locally. The Vault includes an Omarchy desktop panel and a Linux command-line tool.

![AI Vault showing a selected launch recipe, running instances and a vertical GPU capacity display](docs/preview.png)

*Captured from the running Omarchy plugin.* [Live monitoring](docs/live-preview.png) · [Native interface gallery](docs/interface-gallery.jpg)

## Use the panel

- **Capacity** puts downloaded models on the left, launch recipes and running instances in the center, and the memory pillar on the right. Select a model or drag it onto the pillar. Compare sessions, tokens per session, tested speed and memory, then choose **Launch instance**. The preview shows the remaining capacity or shortfall. Click a running band to inspect its instance, or save a workspace to restore several instances together.
- **My models** includes models from connected folders and identifies partial, offline or external files. Choose **Enable in Vault** on a supported standalone local GGUF to verify it in place. Open a model to inspect its files, change settings, browse matching LoRAs or run **Auto optimize**. The optimization screen records each trial, its measured result and the saved recipe.
- **Live** plots sampled memory and throughput. Choose a 1, 5, 15 or 30 minute window. Pause and rewind to inspect a past sample. The history grows while the panel is open. Missing readings appear as unavailable.
- **Find** opens on Hugging Face with an empty search. Browse by task, filter to models estimated to fit the local hardware, or include larger models. Inspect a model to browse published files, quantizations, declared context, related models, card images and base-specific LoRAs. The bandwidth estimate is an idealized ceiling for eligible models. Measured speed comes from an actual run.
- **Settings** controls appearance, model colors, a flat pillar or slim vertical bar, and the Live widgets. **Harnesses** describes installed and available tools. **Storage** connects existing model folders, sets the destination for future downloads and can clear Vault-managed scratch files on unload. **Default LLM** optionally selects a local model to explain benchmark results. **Compact** opens a small desktop-bar panel.

Capacity, protected headroom, runtime budgets and on-disk sizes use decimal GB (one billion bytes). Hardware settings also show the original driver reading. On a GeForce RTX 3090, the advertised 24 GB corresponds to 25.8 decimal GB in this view. [NVIDIA specifications](https://www.nvidia.com/en-us/geforce/graphics-cards/30-series/rtx-3090/)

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
