# AI Vault Toolkit

AI Vault helps you choose and run local models for text, image, video, music, speech and computer use. The command-line controller and Omarchy panel share a catalog of 18 models. Each launch profile pairs runtime settings with a memory budget so you can check what fits alongside work already running.

![AI Vault panel showing a Qwen model, its launch profile, context options and available memory](docs/preview.png)

*The Omarchy panel running in an isolated desktop session. The selected profile shows a recorded benchmark. Model availability and live memory figures are demo data.*

## Explore the Vault

On Linux with Python 3.11 or later, run the following from your checkout.

```sh
./vault/ai-vault catalog
./vault/ai-vault profiles qwen35-4b
./vault/ai-vault assets qwen35-4b
./vault/fetch-assets qwen35-4b
./vault/ai-vault workflow z-image
```

These commands work before you install a model. The catalog ships with launch settings, model file checksums and eight ComfyUI API graphs. The fetch command previews file sizes and destinations. Add `--download` to retrieve pinned upstream files into your local Vault. Some derived assets require local preparation. To serve a model, install its runtime, verify its files, and register a measured memory budget for the chosen preset. The controller uses those measurements for admission and keeps a desktop VRAM reserve. [Vault setup and commands](vault/README.md)

For a sense of how the profiles behave, five models processed the same 32,512-token prompt on an RTX 3090. Time to first token ranged from seven seconds to more than seven minutes. [Measurements and test conditions](docs/performance.md)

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

Open **AI Vault** on the bar to inspect the model inventory, choose a profile and manage named instances.
