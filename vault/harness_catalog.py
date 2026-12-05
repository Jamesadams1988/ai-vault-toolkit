"""Capability and installation directory for local inference and chat tools."""

import shutil

from clients import CLIENTS, bundled_client_dirs, executable
from engines import HARNESSES, installed

# (role, description, strength, trade-off, project URL)
DIRECTORY = {
    "llama": ("Inference", "Runs quantized GGUF models and serves a local chat API.", "Fine control over context and GPU offload.", "Settings and quantization affect fit and speed.", "https://github.com/ggml-org/llama.cpp"),
    "ollama": ("Inference", "Local service for downloading and serving models.", "Simple model management and HTTP API.", "Importing a GGUF can require another copy on disk.", "https://ollama.com/download"),
    "strata": ("Inference", "Streams supported model packs across GPU, RAM and disk.", "Can run larger supported packs.", "Depends on the pack, host memory and storage speed.", "https://github.com/Niko1221/Strata"),
    "comfy": ("Media", "Runs node-based image, video and audio workflows.", "Workflows can combine several stages.", "Models may require specific nodes and dependencies.", "https://docs.comfy.org/"),
    "speech": ("Media", "Runs local Chatterbox speech synthesis.", "Produces audio directly from text.", "Uses a dedicated speech runtime.", "https://github.com/resemble-ai/chatterbox"),
    "northcua": ("Vision", "Connects the NorthCUA vision model to a local endpoint.", "Supports screenshot-based interaction.", "Requires matching vision weights.", "https://github.com/beipo-ai/NorthCUA"),
    "llama-inkling": ("Inference", "Serves Inkling with its native NInfer runtime.", "Supports model-specific kernels and caches.", "Requires a compatible native artifact.", "https://github.com/iamwavecut/ninfer-all"),
    "terminal": ("Chat", "A plain terminal chat with a running model.", "Included with AI Vault.", "Text conversation only.", ""),
    "aider": ("Coding", "Edits a Git working tree through conversation.", "Shows changes as diffs.", "Edit quality depends on the local model.", "https://aider.chat/"),
    "opencode": ("Coding", "Terminal coding assistant with configurable providers.", "Connects to supported local model servers.", "Tool use depends on model capabilities.", "https://opencode.ai/docs/providers/"),
    "pi": ("Coding", "A terminal agent with an extensible toolset.", "Supports custom providers and extensions.", "Provider setup is required for a local server.", "https://github.com/badlogic/pi-mono"),
    "omp": ("Coding", "Oh My Pi adds tools and workflows to a terminal agent.", "Includes coding and editing tools.", "Managed externally in this version of the Vault.", "https://omp.sh/"),
    "dsh": ("Coding", "DeepSeek's command-line agent harness.", "Supports extensions for agent workflows.", "Local provider compatibility needs checking.", "https://github.com/deepseek-ai/deepseek-harness"),
    "maus": ("Coding", "OpenMausBot is a terminal chat and coding harness.", "Offers a terminal interface for local tools.", "Managed externally in this version of the Vault.", "https://github.com/milind-soni/OpenMausBot"),
    "hermes": ("Assistant", "Hermes Agent runs an assistant with persistent skills.", "Can connect to configurable model providers.", "Long tasks can need large model context windows.", "https://github.com/NousResearch/hermes-agent"),
    "codex": ("Coding", "OpenAI’s coding agent for the terminal.", "Inspects and edits a local project.", "Provider configuration lives in Codex.", "https://developers.openai.com/codex/cli/"),
    "claude": ("Coding", "Anthropic’s coding assistant for terminal projects.", "Works across files and Git workflows.", "Requires a supported provider setup.", "https://github.com/anthropics/claude-code"),
    "crush": ("Coding", "Charm’s terminal coding agent.", "Supports multiple model providers.", "Requires its own provider configuration.", "https://github.com/charmbracelet/crush"),
    "kilo": ("Coding", "Kilo’s agent for software projects.", "Offers multiple coding workflows.", "Provider setup is managed in Kilo.", "https://github.com/Kilo-Org/kilocode"),
    "amp": ("Coding", "A coding agent with threads and project tools.", "Organizes coding work by thread.", "Check service and account requirements.", "https://ampcode.com/docs"),
    "gemini": ("Coding", "Google’s terminal agent for Gemini.", "Offers an open-source CLI.", "Requires a supported authentication method.", "https://github.com/google-gemini/gemini-cli"),
    "vllm": ("Inference", "Serves language models with batched requests.", "Designed for concurrent serving.", "Check model and accelerator support.", "https://docs.vllm.ai/en/latest/"),
    "sglang": ("Inference", "A serving framework for language and multimodal models.", "Supports concurrent inference.", "Requires a supported model and backend.", "https://github.com/sgl-project/sglang"),
    "lms": ("Inference", "LM Studio’s CLI for managing and serving local models.", "Can inspect loaded models and run a local server.", "Uses the LM Studio runtime.", "https://lmstudio.ai/docs/cli"),
    "koboldcpp": ("Inference", "Runs GGUF files with a local web interface.", "Bundles a model server and interface.", "Select a suitable build for your accelerator.", "https://github.com/LostRuins/koboldcpp"),
}
USER_REPORTS = {
    "llama": ("A long-time user describes running GGUF models on varied hardware and tuning offload when GPU memory is tight.",
              "https://github.com/ggml-org/llama.cpp/discussions/27085"),
    "comfy": ("A user asked for clearer icons and simpler node layouts to help beginners navigate workflows.",
              "https://github.com/Comfy-Org/ComfyUI/discussions/13312"),
}
EXTRA_NAMES = {"omp": "Oh My Pi", "dsh": "DeepSeek Harness", "maus": "OpenMausBot", "hermes": "Hermes Agent",
               "codex": "Codex CLI", "claude": "Claude Code", "crush": "Crush", "kilo": "Kilo",
               "amp": "Amp", "gemini": "Gemini CLI", "vllm": "vLLM", "sglang": "SGLang",
               "lms": "LM Studio", "koboldcpp": "KoboldCpp"}


def entries():
    result = []
    for key, (role, description, strength, tradeoff, url) in DIRECTORY.items():
        if key in HARNESSES:
            present = installed(key)
        elif key in CLIENTS:
            present = bool(executable(key))
        else:
            command = "openmausbot" if key == "maus" else key
            present = bool(shutil.which(command)) or any(
                shutil.which(str(root / (key + "-install") / "node_modules/.bin" / command))
                for root in bundled_client_dirs())
        report, discussion = USER_REPORTS.get(key, ("", ""))
        result.append(dict(id=key, name=HARNESSES[key][0].split(" · ")[0] if key in HARNESSES else
                           CLIENTS.get(key) or EXTRA_NAMES[key], installed=present, role=role,
                           description=description, strength=strength, tradeoff=tradeoff, url=url,
                           review=report, discussion=discussion, integrated=key in HARNESSES or key in CLIENTS))
    return result
