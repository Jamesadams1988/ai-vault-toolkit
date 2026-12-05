"""Capability and installation directory for local inference and chat tools."""

import shutil
import subprocess
import webbrowser

from clients import CLIENTS, bundled_client_dirs, executable
from engines import HARNESSES, installed

# (role, description, strength, trade-off, project URL)
DIRECTORY = {
    "llama": ("Inference", "Runs quantized GGUF models and serves a local chat API.", "Fine control over context and GPU offload.", "Settings and quantization affect fit and speed.", "https://github.com/ggml-org/llama.cpp"),
    "ollama": ("Inference", "Local service for downloading and serving models.", "Simple model management and HTTP API.", "Importing a GGUF can require another copy on disk.", "https://github.com/ollama/ollama"),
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
    "crush": ("A user liked the terminal interface and reported high token usage when small edits pulled many project files into context.",
              "https://github.com/charmbracelet/crush/issues/1851"),
    "koboldcpp": ("A user trying to offload a long-context model onto an 11 GB GPU reported GPU activity after a maintainer suggested lowering the context and enabling flash attention.",
                  "https://github.com/LostRuins/koboldcpp/discussions/1938"),
    "ollama": ("A laptop user running translation noticed a pause when switching between two models. Their report describes how loading and available memory affected the workflow.",
               "https://github.com/ollama/ollama/issues/7114"),
    "llama": ("A long-time user describes running GGUF models on varied hardware and tuning offload when GPU memory is tight.",
              "https://github.com/ggml-org/llama.cpp/discussions/27085"),
    "comfy": ("A user asked for clearer icons and simpler node layouts to help beginners navigate workflows.",
              "https://github.com/Comfy-Org/ComfyUI/discussions/13312"),
}
EXTRA_NAMES = {"omp": "Oh My Pi", "dsh": "DeepSeek Harness", "maus": "OpenMausBot", "hermes": "Hermes Agent",
               "codex": "Codex CLI", "claude": "Claude Code", "crush": "Crush", "kilo": "Kilo",
               "amp": "Amp", "gemini": "Gemini CLI", "vllm": "vLLM", "sglang": "SGLang",
               "lms": "LM Studio", "koboldcpp": "KoboldCpp"}


# Install only exact packages available in the machine's own configured repositories.
PACKAGES = {"llama":"llama-cpp", "ollama":"ollama", "claude":"claude-code", "gemini":"gemini-cli",
            "opencode":"opencode", "codex":"openai-codex", "aider":"aider-chat", "crush":"crush",
            "koboldcpp":"koboldcpp", "vllm":"vllm", "sglang":"sglang"}
GUIDES = {"ollama":"https://ollama.com/download/linux", "llama":"https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md",
          "comfy":"https://docs.comfy.org/installation/manual_install", "codex":"https://developers.openai.com/codex/cli/",
          "aider":"https://aider.chat/docs/install.html", "pi":"https://github.com/badlogic/pi-mono/tree/main/packages/coding-agent",
          "lms":"https://lmstudio.ai/download", "vllm":"https://docs.vllm.ai/en/latest/getting_started/installation/"}


def available_packages():
    if not shutil.which("pacman") or not shutil.which("xdg-terminal-exec") or not shutil.which("sudo"):
        return set()
    try:
        # Exactly match package names. A stale/missing index falls back to the upstream installer.
        listing = subprocess.run(["pacman","-Slq"], capture_output=True, text=True, timeout=5)
        return set(listing.stdout.splitlines()) & set(PACKAGES.values()) if listing.returncode == 0 else set()
    except (OSError, subprocess.SubprocessError):
        return set()


def install(key):
    if key not in DIRECTORY or key == "terminal":
        raise ValueError("Select an installable harness from the directory.")
    package = PACKAGES.get(key)
    if package and package in available_packages():
        subprocess.Popen(["xdg-terminal-exec", "--title=Install " + package, "--",
                          "sudo", "pacman", "-S", "--needed", "--", package],
                         start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return {"message":"Review the package and finish installation in the terminal."}
    if not webbrowser.open(GUIDES.get(key, DIRECTORY[key][-1])):
        raise ValueError("The installer page could not be opened.")
    return {"message":"Opened the publisher's installation instructions."}


def preview_image(key, url):
    if key == "ollama":
        return "https://files.ollama.com/ollama-app-screenshot.png", "Ollama desktop app · publisher screenshot"
    if url.startswith("https://github.com/"):
        repo = "/".join(url.removeprefix("https://github.com/").split("/")[:2])
        return "https://opengraph.githubassets.com/1/" + repo, "Publisher project card"
    return "", ""


def entries():
    result = []
    packages = available_packages()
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
        image, image_label = preview_image(key, url)
        result.append(dict(package=PACKAGES.get(key) if PACKAGES.get(key) in packages else None,
                           image=image, image_label=image_label, guide=GUIDES.get(key,url), id=key, name=HARNESSES[key][0].split(" · ")[0] if key in HARNESSES else
                           CLIENTS.get(key) or EXTRA_NAMES[key], installed=present, role=role,
                           description=description, strength=strength, tradeoff=tradeoff, url=url,
                           review=report, discussion=discussion, integrated=key in HARNESSES or key in CLIENTS))
    return result
