"""Set up local chat clients for an optimized engine, with per-model settings."""

import hashlib
import json
import os
import shlex
import shutil
import subprocess
import sys
import time
from pathlib import Path

import library
from atomic_files import replacement_path, write_json
from recipe_trials import request as local_request

CLIENTS = {
    "terminal": "Terminal chat",
    "pi": "Pi",
    "opencode": "OpenCode",
    "aider": "Aider",
}
CHAT_ENGINES = {"llama", "ollama", "strata", "llama-inkling"}


def bundled_client_dirs():
    data = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share"))
    return (library.ROOT / "runtime/agents", data / "ai-vault/runtime/agents")


def executable(client):
    if client == "terminal":
        return sys.executable
    override = os.environ.get("AI_VAULT_" + client.upper())
    path = shutil.which(override or client)
    if (
        path
        and Path(path).parent.name == "shims"
        and Path(path).resolve().name == "mise"
    ):
        proc = subprocess.run(
            [str(Path(path).resolve()), "which", client],
            capture_output=True,
            text=True,
            timeout=4,
        )
        path = shutil.which(proc.stdout.strip()) if proc.returncode == 0 else None
    if path or override:
        return path
    for root in bundled_client_dirs():
        candidate = root / (client + "-install") / "node_modules/.bin" / client
        if shutil.which(str(candidate)):
            return str(candidate)
    return None


def directory(model, engine, client):
    key = hashlib.sha256(json.dumps([model, engine, client]).encode()).hexdigest()[:24]
    return library.STATE / "clients" / key


def list_clients(model, options):
    engines = [
        r["id"]
        for r in options["engines"]
        if r["id"] in CHAT_ENGINES and r["available"]
    ]
    if not engines:
        return []
    result = []
    for key, label in CLIENTS.items():
        installed = bool(executable(key))
        configured = [
            e for e in engines if (directory(model, e, key) / "open").is_file()
        ]
        result.append(
            dict(
                id=key,
                name=label,
                available=installed,
                engine_ids=engines,
                configured=bool(configured),
                configured_engines=configured,
                reason="" if installed else f"Install {label} to use this chat app.",
            )
        )
    return result


def configure(model, engine, client, options):
    if client not in CLIENTS or not executable(client):
        raise ValueError("This chat app is unavailable.")
    entry = next((r for r in options["engines"] if r["id"] == engine), {})
    if (
        engine not in CHAT_ENGINES
        or not entry.get("available")
        or not entry.get("optimized")
    ):
        raise ValueError("Auto optimize this engine before setting up a chat app.")
    folder = directory(model, engine, client)
    command = shlex.join(
        [
            str(library.BASE / "ai-vault"),
            "client",
            model,
            "--engine",
            engine,
            "--client",
            client,
        ]
    )
    keys = (
        "AI_VAULT_BACKEND",
        "AI_VAULT_GPU",
        "AI_VAULT_LLAMA_SERVER",
        "AI_VAULT_QWEN4_SERVER",
        "AI_VAULT_OLLAMA",
        "AI_VAULT_STRATA",
        "AI_VAULT_STRATA_ENGINE",
        "AI_VAULT_STRATA_DIR",
        "AI_VAULT_NINFER_SERVER",
        "AI_VAULT_INKLING_WEIGHTS",
        "STRATA_PYTHON",
        "STRATA_COMPONENTS_DIR",
        "AI_VAULT_PI",
        "AI_VAULT_OPENCODE",
        "AI_VAULT_AIDER",
        "LD_LIBRARY_PATH",
    )
    settings = {k: os.environ[k] for k in keys if os.environ.get(k)}
    settings["AI_VAULT_ROOT"] = str(library.ROOT)
    exports = "".join(
        "export " + key + "=" + shlex.quote(val) + "\n" for key, val in settings.items()
    )
    with replacement_path(folder / "open") as temp:
        temp.write_text("#!/bin/sh\n" + exports + "exec " + command + ' "$@"\n')
        temp.chmod(0o700)
    return dict(
        message=f"{CLIENTS[client]} is set up. Open the launcher from a terminal.",
        path=str(folder / "open"),
        client=client,
        model=model,
        engine=engine,
    )


def arguments(client, binary, folder, url, alias, context):
    output = min(2048, max(64, context // 4))
    if client == "pi":
        write_json(
            folder / "models.json",
            {
                "providers": {
                    "vault": {
                        "baseUrl": url,
                        "api": "openai-completions",
                        "apiKey": "local",
                        "models": [
                            {
                                "id": alias,
                                "name": alias,
                                "contextWindow": context,
                                "maxTokens": output,
                            }
                        ],
                    }
                }
            },
        )
        return [binary, "--provider", "vault", "--model", alias], {
            "PI_CODING_AGENT_DIR": str(folder)
        }
    if client == "opencode":
        config = folder / "opencode.json"
        write_json(
            config,
            {
                "provider": {
                    "vault": {
                        "npm": "@ai-sdk/openai-compatible",
                        "name": "AI Vault",
                        "options": {"baseURL": url},
                        "models": {
                            alias: {
                                "name": alias,
                                "limit": {"context": context, "output": output},
                            }
                        },
                    }
                },
                "enabled_providers": ["vault"],
                "model": "vault/" + alias,
            },
        )
        return [binary, "--model", "vault/" + alias], {"OPENCODE_CONFIG": str(config)}
    if client == "aider":
        return [binary, "--model", "openai/" + alias], {
            "OPENAI_API_BASE": url,
            "OPENAI_API_KEY": "local",
        }
    raise ValueError("Unknown chat app.")


def local_environment(settings):
    environment = dict(os.environ, **settings)
    entries = [
        v.strip()
        for key in ("NO_PROXY", "no_proxy")
        for v in environment.get(key, "").split(",")
        if v.strip()
    ]
    direct = ",".join(dict.fromkeys([*entries, "localhost", "127.0.0.1", "::1"]))
    environment.update(NO_PROXY=direct, no_proxy=direct)
    return environment


def completion(port, alias, history):
    data = local_request(
        port,
        "/v1/chat/completions",
        {"model": alias, "messages": history, "max_tokens": 128},
        timeout=120,
    )
    content = data["choices"][0]["message"].get("content")
    if not isinstance(content, str) or not content.strip():
        raise ValueError("The engine returned no reply text.")
    return content


def connect(model, engine, client, prompt=None):
    import recipes
    from instances import instances

    if (
        client not in CLIENTS
        or not (directory(model, engine, client) / "open").is_file()
    ):
        raise ValueError("Set up this chat app for the model first.")
    binary = executable(client)
    if not binary:
        raise ValueError("The configured chat app is no longer installed.")
    opts = recipes.options(model)
    entry = next(
        (r for r in opts["engines"] if r["id"] == engine and r["optimized"]), None
    )
    if not entry:
        raise ValueError(
            "Auto optimize the current model and adapter before opening the chat app."
        )
    # Use a dedicated instance so another recipe or adapter on the same model cannot be reused.
    identity = (
        "chat-"
        + hashlib.sha256(
            json.dumps([model, engine, entry["recipe"]], sort_keys=True).encode()
        ).hexdigest()[:16]
    )
    current = entry["recipe"]["profile"]["id"]
    active = next(
        (
            r
            for r in instances()
            if r["active"]
            and r["model"] == model
            and r["harness"] == engine
            and r["profile"]["id"] == current
        ),
        None,
    )
    if active:
        identity = active["id"]
    else:
        recipes.run(model, engine, instance=identity)
    deadline = time.monotonic() + 150
    while time.monotonic() < deadline:
        row = next((r for r in instances() if r["id"] == identity), None)
        if row and row.get("ready"):
            break
        if row and row.get("state") == "failed":
            raise ValueError("The engine stopped before the chat app could connect.")
        time.sleep(0.4)
    else:
        raise ValueError("The engine did not become ready. Check it under My models.")
    port = int(row["port"])
    url = f"http://127.0.0.1:{port}/v1"
    ids = [m["id"] for m in local_request(port, "/v1/models", timeout=5)["data"]]
    alias = row.get("api_model", model)
    if alias not in ids:
        if len(ids) != 1:
            raise ValueError("The engine did not report a single matching model.")
        alias = ids[0]
    if client == "terminal":
        if prompt:
            return dict(
                message=completion(port, alias, [dict(role="user", content=prompt)])
            )
        history = []
        while True:
            try:
                line = input("You> ").strip()
            except EOFError:
                break
            if not line:
                break
            history.append(dict(role="user", content=line))
            reply = completion(port, alias, history)
            print(reply)
            history.append(dict(role="assistant", content=reply))
        return dict(message="Chat closed.")
    if prompt:
        raise ValueError("--prompt is available with Terminal chat.")
    argv, env = arguments(
        client,
        binary,
        directory(model, engine, client),
        url,
        alias,
        entry["recipe"].get("context", 2048),
    )
    for root in bundled_client_dirs():
        if Path(binary).is_relative_to(root) and (root / "bin/node").is_file():
            env["PATH"] = str(root / "bin") + os.pathsep + os.environ.get("PATH", "")
            break
    os.execve(binary, argv, local_environment(env))


def open_terminal(model, engine, client):
    launcher = directory(model, engine, client) / "open"
    if not launcher.is_file() or client not in CLIENTS:
        raise ValueError("Set up this chat app first.")
    terminals = (
        ("xdg-terminal-exec", []),
        ("kitty", []),
        ("foot", []),
        ("alacritty", ["-e"]),
        ("gnome-terminal", ["--"]),
        ("konsole", ["-e"]),
        ("xterm", ["-e"]),
    )
    if os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"):
        for name, flags in terminals:
            terminal = shutil.which(name)
            if terminal:
                subprocess.Popen(
                    [terminal, *flags, str(launcher)],
                    start_new_session=True,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                return dict(message="Opened " + CLIENTS[client] + ".")
    return dict(
        message="Open this launcher in a terminal: " + str(launcher), path=str(launcher)
    )
