# AI Vault Toolkit

Find an AI model that fits your computer, download it, and use it locally. The Vault includes an Omarchy desktop panel and a Linux command-line tool.

![AI Vault’s Find page showing model choices and how they fit](docs/preview.png)

*The Omarchy panel displaying catalog results with example free memory and model availability.*

## Use the panel

1. Open **Find**. Choose the built-in catalog or **Hugging Face**. Type a model name to see files likely to fit the memory and storage you have free.
2. Choose **Download**. To see bigger text models, turn on **Include larger models**. These can use system memory or, for supported Strata models, stream part of the model from storage.
3. Open **My models**. Pick an available engine and choose **Auto optimize**. The Vault tries local settings, runs a small task, and saves the fastest settings that worked. Choose **Start** to use them.
4. For text models, choose **Set up** beside a chat app. The Vault prepares it for your selected model and engine. Under **Add-ons**, you can find a compatible LoRA, attach it, and optimize again.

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

Open **AI Vault** on the bar and select **Find**.
