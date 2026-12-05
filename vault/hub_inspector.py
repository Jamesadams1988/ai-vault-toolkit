"""Inspect pinned Hub files and optional model-card art without importing publisher code."""

import base64
import ctypes
import json
import re
import struct
from pathlib import PurePosixPath
from urllib.parse import quote, urlencode

import hub
from asset_transfer import components
from resources import gpu_id


def quantization(name):
    match = re.search(
        r"(?<![a-z0-9])(?:I?Q[1-8](?:_[A-Z0-9]+)*|[BF]+16|F32|FP[48])(?=[^a-z0-9]|$)",
        name,
        re.I,
    )
    return match[0].upper() if match else None


def bandwidth(device):
    if device.get("backend") != "nvidia":
        return None
    # NVML uses the same enumeration as the nvidia-smi device selected by the controller.
    try:
        lib = ctypes.CDLL("libnvidia-ml.so.1")
        if lib.nvmlInit_v2() != 0:
            return None
        try:
            handle, clock, width = ctypes.c_void_p(), ctypes.c_uint(), ctypes.c_uint()
            if (
                lib.nvmlDeviceGetHandleByIndex_v2(int(gpu_id()), ctypes.byref(handle))
                or lib.nvmlDeviceGetMaxClockInfo(handle, 2, ctypes.byref(clock))
                or lib.nvmlDeviceGetMemoryBusWidth(handle, ctypes.byref(width))
            ):
                return None
            if clock.value and width.value:
                return round(clock.value * 2 * width.value / 8 / 1000, 1)
        finally:
            lib.nvmlShutdown()
    except (OSError, AttributeError, ValueError):
        return None


DENSE = {
    "llama",
    "mistral",
    "gemma",
    "gemma2",
    "gemma3",
    "phi2",
    "phi3",
    "qwen2",
    "qwen3",
    "qwen35",
    "starcoder2",
}


def roofline(architecture, size, device, per_second):
    if not (
        per_second
        and isinstance(architecture, str)
        and architecture in DENSE
        and type(size) is int
        and size > 0
    ):
        return None
    if size > (device.get("total_mib") or 0) * 1024**2 or device.get("unified_memory"):
        return None
    return round(per_second * 1e9 / size, 1)


def image_dimensions(data):
    if (
        data.startswith(b"\x89PNG\r\n\x1a\n")
        and data[12:16] == b"IHDR"
        and len(data) >= 24
    ):
        return "png", *struct.unpack(">II", data[16:24])
    if data.startswith(b"\xff\xd8"):
        pos = 2
        while pos + 8 < len(data) and data[pos] == 255:
            marker = data[pos + 1]
            if marker == 255:
                pos += 1
                continue
            length = int.from_bytes(data[pos + 2 : pos + 4], "big")
            if length < 2 or pos + 2 + length > len(data) or marker in (0xDA, 0xD9):
                break
            if marker in (0xC0, 0xC1, 0xC2):
                height, width = struct.unpack(">HH", data[pos + 5 : pos + 9])
                return "jpeg", width, height
            pos += 2 + length
    return None


def preview(info):
    siblings = {s["rfilename"]: s for s in info.get("siblings", [])}
    card = info.get("cardData") or {}
    preferred = [card.get("thumbnail")]
    for example in (
        (card.get("widget") or []) if isinstance(card.get("widget"), list) else []
    ):
        if isinstance(example, dict) and isinstance(example.get("output"), dict):
            preferred.append(example["output"].get("url"))
    # Only display publisher files independently listed in the pinned repository.
    names = preferred + [
        n
        for n in siblings
        if re.search(
            r"cover|preview|example|sample|banner|teaser|(?:^|/)images?/", n, re.I
        )
    ]
    attempted = set()
    for name in names:
        if len(attempted) >= 3:
            break
        if (
            not isinstance(name, str)
            or name not in siblings
            or PurePosixPath(name).suffix.lower() not in {".png", ".jpg", ".jpeg"}
        ):
            continue
        size = siblings[name].get("size")
        if type(size) is not int or not 0 < size <= 2 * 1024**2:
            continue
        if name in attempted:
            continue
        attempted.add(name)
        try:
            components(name)
            content = hub._get(
                f"{hub.HOST}/{info['id']}/resolve/{info['sha']}/{quote(name)}", size
            )
            dims = image_dimensions(content)
            if len(content) == size and dims and 0 < dims[1] * dims[2] <= 12_000_000:
                return (
                    "data:image/"
                    + dims[0]
                    + ";base64,"
                    + base64.b64encode(content).decode("ascii")
                )
        except ValueError:
            continue
    return None


def declared_context(config):
    if not isinstance(config, dict):
        return None
    for entry in (config.get("text_config"), config):
        value = (
            entry.get("max_position_embeddings") if isinstance(entry, dict) else None
        )
        if type(value) is int and value > 0:
            return value
    return None


def inspect(repo, revision, filename=None):
    import finder

    info = hub._detail(repo, revision)
    base = hub._base_model(info, "quantized") or info["id"]
    gguf = info.get("gguf") or {}
    ctx = gguf.get("context_length")
    if not isinstance(ctx, int) or ctx <= 0:
        ctx = declared_context(info.get("config"))
        sibling = next(
            (s for s in info.get("siblings", []) if s["rfilename"] == "config.json"),
            None,
        )
        if (
            not ctx
            and sibling
            and type(sibling.get("size")) is int
            and 0 < sibling["size"] <= 1024**2
        ):
            try:
                _, cfg = hub._config(info, sibling)
                ctx = declared_context(cfg)
            except (ValueError, OSError):
                pass
    quants = {
        quantization(f["rfilename"])
        for f in info.get("siblings", [])
        if hub._format(f["rfilename"], "model", False)
    }
    device = finder.snapshot()
    bw = bandwidth(device)
    weight = next(
        (f for f in info.get("siblings", []) if f["rfilename"] == filename), {}
    )
    ceiling = (
        roofline(gguf.get("architecture"), weight.get("size"), device, bw)
        if filename and hub._format(filename, "model", False)
        else None
    )
    return dict(
        repo=info["id"],
        revision=info["sha"],
        base=base,
        estimated_tps=ceiling,
        context_length=ctx if type(ctx) is int and ctx > 0 else None,
        architecture=gguf.get("architecture"),
        quantizations=sorted(quants - {None}),
        preview=preview(info),
        bandwidth_gbs=bw,
        device=device.get("device_name"),
        **hub._repo_card(info),
    )


def derivatives(base, search="", sort="downloads"):
    base = hub._repo(base)
    if (
        sort not in {"downloads", "likes", "lastModified", "trendingScore"}
        or len(search) > 192
    ):
        raise ValueError("Invalid related-model query")
    tag = "base_model:finetune:" + base
    query = urlencode(
        {
            "filter": tag,
            "search": search,
            "limit": 32,
            "sort": sort,
            "direction": -1,
            "full": "true",
        }
    )
    rows = json.loads(hub._get(hub.HOST + "/api/models?" + query))
    return [
        dict(repo=r["id"], likes=r.get("likes"), downloads=r.get("downloads"))
        for r in rows
        if not r.get("private")
        and not r.get("gated")
        and tag.casefold() in {t.casefold() for t in r.get("tags", [])}
        and hub.REPO.fullmatch(r.get("id", ""))
    ]
