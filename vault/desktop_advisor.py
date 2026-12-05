"""Discover the desktop's selected agent and run an explicitly selected advisor."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import tomllib


def codex_config():
    folder = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    try:
        config = tomllib.loads((folder / "config.toml").read_text())
        profile = config.get("profile")
        profiles = config.get("profiles")
        if isinstance(profile, str) and isinstance(profiles, dict) and isinstance(profiles.get(profile), dict):
            config.update(profiles[profile])
        return config
    except (OSError, ValueError, TypeError):
        return {}


def discover():
    binary = shutil.which("omarchy-default-agent")
    if not binary:
        return {"available":False, "reason":"This desktop does not report an Omarchy default agent."}
    try:
        result = subprocess.run([binary], capture_output=True, text=True, timeout=3, check=True)
    except (OSError, subprocess.SubprocessError):
        return {"available":False,"reason":"Could not read the desktop default agent."}
    agent = result.stdout.strip()
    if not agent:
        return {"available":False, "reason":"Choose a default coding agent in Omarchy first."}
    config = codex_config() if agent == "codex" else {}
    model = config.get("model") if isinstance(config.get("model"), str) else ""
    supported = agent in {"codex","claude"} and bool(shutil.which(agent))
    reason = "" if supported else "Use a local API address for this agent's model."
    if agent == "codex" and config.get("model_provider", "openai") != "openai":
        supported = False
        reason = "This Codex setup uses a custom provider. Select its local API address in Vault."
    return {"agent":agent, "model":model or "", "available":supported, "reason":reason,
            "name":{"codex":"Codex", "claude":"Claude Code"}.get(agent,agent)}


def complete(prompt, desktop):
    if not desktop.get("available"):
        raise ValueError(desktop.get("reason") or "The desktop advisor is unavailable.")
    agent = desktop["agent"]
    with tempfile.TemporaryDirectory(prefix="vault-advice-") as folder:
        if agent == "codex":
            # Retain the user's login while choosing only the discovered model for this text request.
            # No integrations, hooks, tools or project are needed to discuss numeric trial data.
            args = ["codex", "--ask-for-approval", "never", "exec", "--ephemeral", "--skip-git-repo-check",
                    "--ignore-user-config", "--ignore-rules", "--sandbox", "read-only",
                    "-c", 'web_search="disabled"', "-o", str(Path(folder)/"reply")]
            for feature in ("apps","plugins","hooks","shell_tool","unified_exec"):
                args.extend(["--disable",feature])
            if desktop.get("model"):
                args.extend(["--model",desktop["model"]])
            args.append("-")
        elif agent == "claude":
            args = ["claude","-p","--safe-mode","--tools","","--strict-mcp-config","--mcp-config",
                    json.dumps({"mcpServers":{}}),"--no-session-persistence","--output-format","text"]
        else:
            raise ValueError("Choose a supported desktop agent or a local endpoint.")
        reply = subprocess.run(args, input=prompt, cwd=folder, capture_output=True, text=True, timeout=80)
        if reply.returncode:
            raise ValueError("The desktop agent could not return a response. Check its sign-in and connection.")
        if agent == "codex":
            with (Path(folder) / "reply").open() as output:
                return output.read(12000).strip()
        return reply.stdout[:12000].strip()
