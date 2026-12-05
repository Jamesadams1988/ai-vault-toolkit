# AI Vault Toolkit

Find an AI model that fits your computer, download it, and use it locally. The Vault includes an Omarchy desktop panel and a Linux command-line tool.

![AI Vault’s combined live dashboard with charts, measured launch recipes, a running instance and a banded memory cylinder](preview.png)

*Captured from the installed Omarchy plugin.* [Live dashboard](docs/live-preview.png) · [Native interface gallery](docs/interface-gallery.jpg)

## Install the Omarchy plugin

Install the plugin on an Omarchy desktop with the Quickshell plugin system, Git, and Python 3.11 or later.

```sh
omarchy plugin add https://github.com/Jamesadams1988/ai-vault-toolkit --enable
```

Choose a bar position when prompted, then click **AV** to open **Live & capacity**. The plugin includes its Python controller. Open **Find** to browse Hugging Face, or use **Settings → Storage** to connect an existing model folder.

Hugging Face searches and downloads need an internet connection. To run models, you also need a working systemd user session and a compatible inference engine. For example, install llama.cpp or Ollama for a supported GGUF text model. **Settings → Harnesses** shows which tools are installed and where to get others. [Engine and hardware requirements](vault/README.md)

To update a Git-installed copy, run `omarchy plugin update local.ai-vault`. If you installed an earlier version by hand, back up any edits to the plugin directory and follow the removal steps below before using the new install command. An existing controller override continues to take precedence over the bundled controller.

## Remove the plugin

Unload any running models from **Live & capacity**, then remove the widget with this command.

```sh
omarchy plugin remove local.ai-vault
```

Models, recipes, and workspaces stay in your Vault data directory (normally `~/.local/share/ai-vault-toolkit`). Libraries stored outside the plugin and separately installed engines also survive removal. To hide the widget temporarily, use `omarchy plugin disable local.ai-vault`. Restore it with `omarchy plugin enable local.ai-vault`.

## Use the panel

- **Live & capacity** opens with memory and throughput charts above your library, running instances and GPU cylinder. Pause and rewind up to 30 minutes of recorded samples. Select or drop a model to compare recipes by sessions, context, memory and speed. Red recipes show the shortfall before you select one. If the measured recipes exceed capacity, inspect a lower-context or offload proposal and test it. A saved workspace has its own card with its instances, launch controls and ordering.
- **My models** groups local downloads into expandable task categories. Search to find a model across all groups. Supported standalone GGUFs from connected folders can be verified and enabled in place.
- **Find** searches Hugging Face from a blank query. The task and filter menus open over the results. Inspect published files, quantizations, context, related models and base-specific LoRAs.
- **Auto optimize** opens a plan. Choose a workload, set the sessions and tokens per session, then select the configurations to compare. **Start comparison** runs the trials. Follow the current stage, throughput per trial, successful recipes and any available hardware ceiling. A tested short benchmark applies to the workload shown.
- **Settings** controls appearance, model colors, a rounded cylinder or vertical bar, and chart visibility. **Harnesses** shows installed and available tools, artwork, pros, cons and sourced user reports. Install a supported system package or open the publisher’s guide. **Storage** manages download and library folders and optional scratch cleanup. **Default LLM** selects a local endpoint or a supported Omarchy default coding agent to advise on benchmark plans and results.
- **Unlock layout** in the footer to move the labeled handles or use their arrows. Lock the layout when finished. Each group keeps its order across restarts.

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

## License

The Omarchy plugin is distributed under the [MIT License](LICENSE). Model weights, adapters, and third-party engines have their own licenses. See the publisher’s model card or project for its terms.
