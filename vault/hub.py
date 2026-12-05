"""Find public Hub artifacts, pin their provenance, and install verified local models."""

from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import io
import os
from pathlib import Path
import re
import shutil
import struct
from urllib.parse import quote, urlencode
from urllib.request import Request

from asset_transfer import components, process_asset, public_open, validate
from atomic_files import write_json
import library
import peft_conversion
from profiles import MAX_NATIVE_CONTEXT

HOST = "https://huggingface.co"
REPO = re.compile(r"[A-Za-z0-9_-][A-Za-z0-9_.-]*/[A-Za-z0-9_-][A-Za-z0-9_.-]*")
REVISION = re.compile(r"[0-9a-f]{40}")
STRATA = "strata-engine/Qwen4-35B-A3B-Strata"
STRATA_MODEL = re.compile(r"Qwen4-35B-A3B-(Compact|Balanced|Ultra)\.strata")
STRATA_SIDECARS = (
    "Qwen4-35B-A3B-PLE-Q4.gguf",
    "tokenizer/tokenizer.json",
    "tokenizer/tokenizer_config.json",
    "tokenizer/chat_template.jinja",
    "tokenizer/generation_config.json",
)


def _get(url, maximum=16 * 1024**2):
    with public_open(
        Request(url, headers={"User-Agent": "AI-Vault-Toolkit", "Accept-Encoding": "identity"})
    ) as resp:
        body = resp.read(maximum + 1)
    if len(body) > maximum:
        raise ValueError("Public Hub metadata exceeded the size limit")
    return body


def _repo(name):
    if not isinstance(name, str) or not REPO.fullmatch(name) or len(name) > 192:
        raise ValueError("Expected a public Hugging Face owner/repository")
    return name


def _revision(value):
    if not isinstance(value, str) or not REVISION.fullmatch(value):
        raise ValueError("Expected an immutable Hub revision from the search results")
    return value


def _kind(value):
    if value not in ("model", "adapter"):
        raise ValueError("Choose model or adapter")


def _detail(repo, revision=None):
    path = HOST + "/api/models/" + _repo(repo)
    if revision:
        path += "/revision/" + _revision(revision)
    info = json.loads(_get(path + "?blobs=true"))
    if (
        info.get("id", "").lower() != repo.lower()
        or info.get("private")
        or info.get("gated")
        or info.get("disabled")
    ):
        raise ValueError("A public, ungated model repository is required")
    _revision(info.get("sha"))
    if revision and info["sha"] != revision:
        raise ValueError("Hub metadata did not match the selected revision")
    return info


def _base_model(info, relation):
    prefix = "base_model:" + relation + ":"
    names = {v[len(prefix) :] for v in info.get("tags", []) if v.startswith(prefix)}
    card = info.get("cardData") or {}
    if card.get("base_model_relation") == relation:
        value = card.get("base_model")
        names.update([value] if isinstance(value, str) else value or [])
    if len(names) == 1:
        value = names.pop()
        if isinstance(value, str) and REPO.fullmatch(value):
            return value
    return None


def _sources(model, online=False):
    definition = library.model_by_id(model)
    if definition.get("kind") != "text" or "llama" not in definition.get("harnesses", ()):
        return set()
    if definition.get("source_repo"):
        return {v for v in (definition["source_repo"], definition.get("base_model")) if v}
    # Packaged GGUFs carry the publishing repository and immutable revision.
    # Resolve their quantization ancestry once so adapter launches work offline.
    asset = library.assets().get(definition.get("model"))
    if not asset or not asset.get("repo") or not asset.get("revision"):
        return set()
    repo = asset["repo"]
    key = repo + "@" + asset["revision"]
    known = library.hub_manifest().get("packaged_bases", {})
    if online and key not in known:
        info = _detail(repo, asset["revision"])
        known[key] = _base_model(info, "quantized")
        with library.lock():
            manifest = library.hub_manifest()
            manifest.setdefault("packaged_bases", {})[key] = known[key]
            write_json(library.hub_manifest_path(), manifest)
    return {v for v in (repo, known.get(key)) if v}


def _asset(info, sibling, small_git_file=False, data=None):
    """Only small, explicitly required sidecars may use Git blob identity."""
    name = sibling["rfilename"]
    components(name)
    size = sibling.get("size")
    lfs = sibling.get("lfs") or {}
    if type(size) is not int or size <= 0:
        raise ValueError("Missing a positive Hub file size")
    if lfs.get("size") == size and re.fullmatch(r"[0-9a-f]{64}", lfs.get("sha256", "")):
        digest = lfs["sha256"]
    elif small_git_file and size <= 1024**2 and REVISION.fullmatch(sibling.get("blobId", "")):
        if data is None:
            data = _get(f"{HOST}/{info['id']}/resolve/{info['sha']}/{quote(name)}", size)
        git_object = f"blob {size}\0".encode() + data
        if len(data) != size or hashlib.sha1(git_object).hexdigest() != sibling["blobId"]:
            raise ValueError("Tokenizer file differs from the pinned Git blob")
        digest = hashlib.sha256(data).hexdigest()
    else:
        raise ValueError("Missing a pinned Hub SHA-256")
    asset = dict(repo=info["id"], revision=info["sha"], source=name, size=size, sha256=digest)
    validate(asset)
    return asset


def _config(info, sibling):
    name = sibling["rfilename"]
    parts = components(name)
    if parts[-1] not in ("config.json", "adapter_config.json") or not 0 < sibling["size"] <= 1024**2:
        raise ValueError("A small pinned JSON configuration is required")
    body = _get(f"{HOST}/{info['id']}/resolve/{info['sha']}/{quote(name)}", sibling["size"])
    pin = _asset(info, sibling, small_git_file=True, data=body)
    if len(body) != pin["size"] or hashlib.sha256(body).hexdigest() != pin["sha256"]:
        raise ValueError("Configuration differs from its pinned digest")
    value = json.loads(body)
    if not isinstance(value, dict):
        raise ValueError("Invalid Hub JSON configuration")
    return pin, value


def _peft_plan(info, siblings, filename, base, parsed_config=None):
    if not peft_conversion.converter():
        raise ValueError(
            "Set AI_VAULT_LORA_CONVERTER to llama.cpp's local convert_lora_to_gguf.py, or select a GGUF export."
        )
    config_name = str(Path(filename).with_name("adapter_config.json"))
    if config_name not in siblings:
        raise ValueError("The PEFT export needs adapter_config.json beside its weights.")
    adapter_config, config = parsed_config or _config(info, siblings[config_name])
    declared = config.get("base_model_name_or_path")
    if not isinstance(declared, str) or declared.casefold() != base.casefold():
        raise ValueError("The adapter configuration and published base model do not match.")
    if (
        config.get("peft_type") != "LORA"
        or config.get("bias", "none") != "none"
        or any(
            config.get(k)
            for k in (
                "use_dora",
                "use_rslora",
                "modules_to_save",
                "rank_pattern",
                "alpha_pattern",
                "lora_bias",
            )
        )
    ):
        raise ValueError("This PEFT configuration needs a publisher-provided GGUF export.")
    # Some adapters leave the base commit unspecified. Resolve the config once per
    # immutable adapter export, including across a search and a later CLI process.
    key = f"{info['id']}@{info['sha']}/{config_name}"
    base_config = library.hub_manifest().get("conversion_configs", {}).get(key)
    if base_config is None:
        requested = config.get("revision")
        if requested and requested != "main":
            _revision(requested)
        details = _detail(base, requested if requested != "main" else None)
        base_file = next((s for s in details["siblings"] if s["rfilename"] == "config.json"), None)
        if not base_file:
            raise ValueError("The declared base repository has no pinned config.json.")
        candidate, _ = _config(details, base_file)
        with library.lock():
            manifest = library.hub_manifest()
            base_config = manifest.setdefault("conversion_configs", {}).setdefault(key, candidate)
            write_json(library.hub_manifest_path(), manifest)
    return adapter_config, base_config


def _format(name, kind, adapter_repo):
    if re.search(r"-\d+-of-\d+\.gguf$", name, re.I):
        return None
    file = name.lower().rsplit("/", 1)[-1]
    if file.startswith(
        (
            "mmproj",
            "projector",
            "imatrix",
            "mtp-",
            "vision-",
            "tokenizer",
            "token-embd",
            "ple-",
            "vocab-",
        )
    ) or re.search(
        r"[-_.](?:mtp|mmproj|projector|imatrix|vae|clip|vision|refusal-direction|dense|token-embd)(?:[-_.]|$)",
        file,
    ):
        return None
    adapter_name = bool(re.search(r"(?:^|[/_.-])(?:lora|adapter)(?:[/_.-]|$)", name.lower()))
    if kind == "adapter" and file == "adapter_model.safetensors":
        return "safetensors"
    if not file.endswith(".gguf"):
        return None
    if kind == "adapter" and (adapter_name or adapter_repo):
        return "gguf"
    if kind == "model" and not adapter_repo and not adapter_name:
        return "gguf"
    return None


def _local_path(kind, asset):
    prefix = "models" if kind == "model" else "adapters"
    return f"{prefix}/hub/{asset['repo']}/{asset['revision']}/{asset['source']}"


def _check_space(files):
    root = library.download_root(write=True)
    directory = next(path for path in (root, *root.parents) if path.is_dir())
    if sum(library.missing_bytes(n, a) for n, a in files.items()) > shutil.disk_usage(directory).free:
        raise ValueError("Insufficient storage for the remaining bundle files")


def _lora_header(asset):
    """Read only the pinned metadata prefix. Adapter relationship tags also occur on merged checkpoints."""
    url = validate(asset)
    limit = 32768
    try:
        req = Request(url, headers={"Range": f"bytes=0-{limit - 1}", 'Accept-Encoding': 'identity'})
        with public_open(req) as reply:
            data = reply.read(limit)
        fields = _gguf_fields(io.BytesIO(data), len(data), header_only=True)
        return fields.get("general.type") == "adapter" and fields.get("adapter.type") == "lora"
    except (OSError, ValueError, struct.error):
        return False


def _repo_card(info):
    card = info.get("cardData") or {}
    languages = card.get("language", [])
    return dict(task=info.get("pipeline_tag"), license=card.get("license") if isinstance(card.get("license"), str) else None,
                languages=[languages] if isinstance(languages, str) else languages,
                downloads=info.get("downloads"), likes=info.get("likes"))


def _rows(info, kind, sources, *, filename=None):
    repo = info["id"]
    gguf = info.get("gguf") or {}
    source = _base_model(info, "quantized") or repo
    adapter_base = _base_model(info, "adapter")
    adapter_repo = adapter_base or any(t.startswith("base_model:adapter:") for t in info.get("tags", []))
    siblings = {s["rfilename"]: s for s in info.get("siblings", [])}
    if info.get("pipeline_tag") not in (
        None,
        "text-generation",
        "image-text-to-text",
        "text2text-generation",
        "conversational",
        "summarization",
        "translation",
        "question-answering",
    ):
        return []
    tags = set(info.get("tags", []))
    if repo.lower() != STRATA.lower() and (
        "strata" in tags or any(n.endswith(".strata") for n in siblings)
    ):
        return []
    if tags.intersection(
        ("diffusers", "text-to-image", "text-to-video", "text-to-audio", "text-to-speech")
    ):
        return []
    sidecars = None
    rows = []
    for name, sibling in siblings.items():
        if filename and name != filename:
            continue
        if repo.lower() == STRATA.lower():
            fmt = "strata" if kind == "model" and STRATA_MODEL.fullmatch(name) else None
        else:
            fmt = _format(name, kind, adapter_repo)
        if not fmt:
            continue
        try:
            asset = _asset(info, sibling)
        except ValueError:
            continue
        bundle = [asset]
        if fmt == "strata":
            if not all(n in siblings for n in STRATA_SIDECARS):
                continue
            if sidecars is None:
                sidecars = [_asset(info, siblings[n], small_git_file=True) for n in STRATA_SIDECARS]
            bundle.extend(sidecars)
        file_base = adapter_base
        parsed = None
        peft_lora = False
        if fmt == "safetensors":
            config_sibling = siblings.get(str(Path(name).with_name("adapter_config.json")))
            if config_sibling:
                try:
                    parsed = _config(info, config_sibling)
                    declared = parsed[1].get("base_model_name_or_path")
                    if isinstance(declared, str) and REPO.fullmatch(declared):
                        peft_lora = parsed[1].get("peft_type") == "LORA" and (not file_base or declared.casefold() == file_base.casefold())
                        file_base = declared
                except ValueError:
                    pass
        reason = ""
        if kind == "adapter":
            if not file_base:
                reason = "The publisher has not identified an exact adapter base model."
            elif sources is None:
                reason = "Select the local base model to check compatibility."
            elif file_base.casefold() not in {s.casefold() for s in sources}:
                reason = "The declared adapter base does not match this local model."
            elif fmt == "gguf" and not _lora_header(asset):
                reason = "The pinned GGUF header does not confirm a LoRA adapter."
            elif fmt == "safetensors" and not peft_lora:
                reason = "The pinned PEFT configuration must identify a LoRA for this base. Choose a verified GGUF export."
            elif fmt == "safetensors":
                try:
                    bundle.extend(_peft_plan(info, siblings, name, file_base, parsed))
                except ValueError as error:
                    reason = str(error)
        rows.append(
            dict(
                repo=repo,
                filename=name,
                revision=info["sha"],
                size=asset["size"],
                sha256=asset["sha256"],
                kind=kind,
                format=fmt,
                base_model=file_base if kind == "adapter" else source,
                matches_base=bool(file_base and sources and file_base.casefold() in {s.casefold() for s in sources}),
                verified_peft_lora=peft_lora,
                compatible=not reason,
                downloadable=not reason,
                reason=reason,
                bundle_files=bundle,
                total_bytes=sum(a["size"] for a in bundle),
                missing=sum(library.missing_bytes(_local_path(kind, a), a) for a in bundle),
                architecture=gguf.get("architecture"),
                context_length=gguf.get("context_length"),
                parameters=gguf.get("total"),
                **_repo_card(info),
            )
        )
    return rows


def search(query, kind, base=None, limit=8, *, filters=None, remote_base=None, browse_cards=False):
    """Return file choices with immutable revisions and full bundle byte counts."""
    _kind(kind)
    if type(limit) is not int or not 1 <= limit <= 32:
        raise ValueError("Choose between 1 and 32 Hub repositories")
    query = (query or "").strip()
    if len(query) > 192:
        raise ValueError("Hub search query is too long")
    sources = _sources(base, online=True) if kind == "adapter" and base else None
    if remote_base:
        info = _detail(*remote_base)
        sources = {info["id"], _base_model(info, "quantized") or info["id"]}
    if kind == "adapter" and (base or remote_base) and not sources:
        return []
    filters = filters or {}
    tasks = list(dict.fromkeys(filters["task"].split(","))) if filters.get("task") else []
    if len(tasks) > 32 or "" in tasks:
        raise ValueError("Choose between 1 and 32 task filters")
    library_filter = filters.get("library")
    language = filters.get("language")
    license_tag = filters.get("license")
    author = filters.get("author")
    sort = filters.get("sort", "downloads")
    if sort not in ("downloads", "likes", "lastModified", "trendingScore"):
        raise ValueError("Unknown Hub sort order")
    for tag in (*tasks, library_filter, language, license_tag, author):
        if tag and not re.fullmatch(r"[a-zA-Z0-9_.-]{1,100}", tag):
            raise ValueError("Invalid Hub filter")
    def rows_for(info):
        rows = _rows(info, kind, sources)
        if not rows and browse_cards and kind == "model":
            return [dict(repo=info["id"], revision=info["sha"], filename="", format=info.get("library_name") or "repository",
                         name=info["id"], size=None, downloadable=False, base_model=_base_model(info, "quantized") or info["id"],
                         reason="No supported local weight file was found at this revision.", **_repo_card(info))]
        return rows
    if REPO.fullmatch(query) and not any((tasks, library_filter, language, license_tag, author)):
        return rows_for(_detail(query))
    default_filters = [] if browse_cards or library_filter else ["gguf"]
    if kind == "adapter":
        default_filters = ["lora"]
    filter_tags = [t for t in [library_filter, language, "license:" + license_tag if license_tag else ""] if t]

    def listings(filters, term=query, count=limit):
        params = [("search", term), ("limit", count), ("sort", sort), ("direction", "-1"), ("full", "true")]
        if author:
            params.append(("author", author))
        filters = list(dict.fromkeys(filters + filter_tags))
        listing = json.loads(
            _get(HOST + "/api/models?" + urlencode(params + [("filter", f) for f in filters]))
        )
        return [
            r for r in listing
            if not r.get("gated") and not r.get("private") and not r.get("disabled")
        ]

    if kind == "adapter" and sources:
        # Prefer explicitly matched adapters, including PEFT-only files.
        repos = []
        for tagged in (True, False):
            for source in sorted(sources):
                repos.extend(
                    listings(["base_model:adapter:" + source] + (["gguf"] if tagged else []))
                )

    elif tasks:
        # Hub filters intersect. Fetch each selected task, then rank their union
        # before imposing the shared inspection limit.
        query_filters = [default_filters + [task] for task in tasks]
        if len(tasks) == 1:
            repos = listings(query_filters[0])
        else:
            with ThreadPoolExecutor(max_workers=4) as pool:
                batches = pool.map(listings, query_filters)
                repos = [repo for batch in batches for repo in batch]
            fallback = "" if sort == "lastModified" else 0
            repos.sort(key=lambda r: r.get(sort) or fallback, reverse=True)
        repos = [r for r in repos if r.get("pipeline_tag") in tasks or any(t in (r.get("tags") or []) for t in tasks)]
    else:
        repos = listings(default_filters)
        if kind == "model" and not filter_tags and not author and re.search(r"\b(?:strata|qwen4)\b", query, re.I):
            info = _detail(STRATA)
            repos.insert(0, info)
    repos = list(dict.fromkeys((r["id"], _revision(r["sha"])) for r in repos))[:limit]

    def choices(item):
        try:
            return rows_for(_detail(*item))
        except ValueError as error:
            if str(error).endswith(("HTTP 403", "HTTP 404")) or "public, ungated" in str(error):
                return []
            raise

    with ThreadPoolExecutor(max_workers=4) as pool:
        return [row for group in pool.map(choices, repos) for row in group]


def describe(repo, filename, kind, base=None, *, revision):
    _kind(kind)
    _repo(repo)
    _revision(revision)
    components(filename)
    sources = _sources(base, online=True) if kind == "adapter" and base else None
    rows = _rows(_detail(repo, revision), kind, sources, filename=filename)
    if not rows:
        raise ValueError("Selected file is not a supported pinned artifact at this revision")
    return rows[0]


def gguf_metadata(path):
    """Read scalar GGUF v2/v3 metadata, skipping tokenizer arrays and all tensor data."""
    with Path(path).open("rb") as fp:
        return _gguf_fields(fp, os.fstat(fp.fileno()).st_size)


def _gguf_fields(fp, length, header_only=False, local_import=False, architecture_only=False, attention_only=False):
    def read(size):
        data = fp.read(size)
        if len(data) != size:
            raise ValueError("Truncated GGUF metadata")
        return data

    def integer(size):
        return int.from_bytes(read(size), "little")

    def skip(size):
        if size > length - fp.tell():
            raise ValueError("Truncated GGUF metadata")
        fp.seek(size, 1)

    def string(limit):
        size = integer(8)
        if size > limit:
            skip(size)
            return None
        return read(size).decode("utf-8", errors="replace")

    if read(4) != b"GGUF" or integer(4) not in (2, 3):
        raise ValueError("Expected GGUF v2/v3 weights")
    tensors, count = integer(8), integer(8)
    if not tensors or count > 65536:
        raise ValueError("Invalid GGUF tensor or metadata count")
    scalars = {
        0: "B",
        1: "b",
        2: "H",
        3: "h",
        4: "I",
        5: "i",
        6: "f",
        7: "?",
        10: "Q",
        11: "q",
        12: "d",
    }
    metadata = {}
    for _ in range(count):
        key, typ = string(1024), integer(4)
        if attention_only and key and key.startswith("tokenizer."):
            return metadata
        if typ == 9:
            item, n = integer(4), integer(8)
            if local_import and key == "tokenizer.ggml.tokens":
                metadata["has_tokenizer"] = item == 8 and 2 <= n <= 2_000_000
            if item in scalars:
                skip(n * struct.calcsize("<" + scalars[item]))
            elif item == 8 and n <= 2_000_000:
                for _ in range(n):
                    skip(integer(8))
            else:
                raise ValueError("Unsupported GGUF metadata array")
        elif typ == 8:
            if local_import and key == "tokenizer.chat_template":
                metadata["has_chat_template"] = bool(string(1024 * 1024))
                continue
            value = string(1024)
            if key and value is not None:
                metadata[key] = value
                if architecture_only and key == "general.architecture":
                    return metadata
        elif typ in scalars:
            fmt = "<" + scalars[typ]
            value = struct.unpack(fmt, read(struct.calcsize(fmt)))[0]
            if key:
                metadata[key] = value
        else:
            raise ValueError("Unsupported GGUF metadata type")
        if header_only and (metadata.get("general.type") == "model" or
                            "general.type" in metadata and "adapter.type" in metadata):
            break
    if local_import:
        if tensors > 1_000_000:
            raise ValueError("Invalid tensor count")
        minimum_end = 0
        alignment = metadata.get("general.alignment", 32)
        if type(alignment) is not int or not 1 <= alignment <= 4096 or alignment & (alignment - 1):
            raise ValueError("Invalid GGUF alignment")
        for _ in range(tensors):
            if not string(1024):
                raise ValueError("Invalid tensor name")
            dimensions = integer(4)
            if not 1 <= dimensions <= 4:
                raise ValueError("Invalid tensor shape")
            elements = 1
            for _ in range(dimensions):
                width = integer(8)
                if not 1 <= width <= 2**32:
                    raise ValueError("Invalid tensor size")
                elements *= width
            integer(4)  # ggml storage type, validated by the inference engine
            offset = integer(8)
            if offset % alignment:
                raise ValueError("Invalid tensor offset")
            minimum_end = max(minimum_end, offset + (elements + 7) // 8)
        payload = (fp.tell() + alignment - 1) // alignment * alignment
        if payload + minimum_end > length:
            raise ValueError("The GGUF tensor payload is incomplete")
    return metadata


def _receive(name, asset):
    if not library.verified(name, asset):
        process_asset(
            library.download_root(write=True), name, asset, True, opener=public_open, record=library.record_asset(name, asset)
        )
    if not library.verified(name, asset):
        raise ValueError("Provide and verify the pinned asset locally: " + name)


def download_catalog(model):
    definition = library.model_by_id(model)
    files = library.assets()
    _check_space({n: files[n] for n in definition["required"]})
    for name in definition["required"]:
        _receive(name, files[name])
    return dict(id=model, model=model, message="Verified all required catalog files")


def _check_architecture(base, adapter_arch):
    known = library.model_by_id(base).get("architecture")
    if known and adapter_arch and known != adapter_arch:
        raise ValueError("The LoRA GGUF architecture differs from the selected base model")


def download(repo, filename, kind, base=None, *, revision):
    row = describe(repo, filename, kind, base, revision=revision)
    if not row["downloadable"]:
        raise ValueError(row["reason"])
    path = _local_path(kind, row["bundle_files"][0])
    identity = "hf-" + hashlib.sha256(path.encode()).hexdigest()[:24]
    files = {_local_path(kind, a): a for a in row["bundle_files"]}
    _check_space(files)
    for name, asset in files.items():
        _receive(name, asset)
    metadata = {}
    if row["format"] == "gguf":
        metadata = gguf_metadata(library.asset_path(path))
        category = metadata.get("general.type", "model")
        if kind == "adapter" and (category != "adapter" or metadata.get("adapter.type") != "lora"):
            raise ValueError("Selected GGUF is not a LoRA adapter")
        if kind == "adapter":
            _check_architecture(base, metadata.get("general.architecture"))
        if kind == "model" and (
            category != "model" or metadata.get("general.architecture") in ("clip", "mmproj", "vision")
        ):
            raise ValueError("Selected GGUF is not standalone text-model weights")
    result = dict(
        row,
        id=identity,
        model=identity if kind == "model" else base,
        path=path,
        missing=0,
        message="Downloaded and verified",
    )
    if row["format"] == "safetensors":
        saved = library.hub_manifest()["adapters"].get(identity)
        if saved and library.verified(saved["path"], saved):
            return dict(saved, model=base, message="Verified the existing LoRA conversion")
        weights, adapter_config, base_config = (library.asset_path(n) for n in files)
        if row["size"] * 2 + 1024**2 > shutil.disk_usage(library.download_root(write=True)).free:
            raise ValueError("Insufficient space for the converted LoRA weights")
        derived_path, digest = peft_conversion.convert(
            weights, adapter_config, base_config, gguf_metadata
        )
        _check_architecture(base, gguf_metadata(library.asset_path(derived_path)).get("general.architecture"))
        files[derived_path] = digest
        result.update(
            path=derived_path,
            format="gguf",
            source_format="safetensors",
            source_sha256=row["sha256"],
            base_config=row["bundle_files"][-1],
            **digest,
            message="Converted and verified the GGUF LoRA",
        )
    with library.lock():
        if not all(library.verified(n, a) for n, a in files.items()):
            raise ValueError("Verified weights changed while registering")
        manifest = library.hub_manifest()
        manifest["assets"].update(files)
        if kind == "adapter":
            manifest["adapters"][identity] = result
        else:
            arch = metadata.get("general.architecture") or row.get("architecture")
            context = metadata.get(f"{arch}.context_length") or row.get("context_length")
            context = context if type(context) is int and context > 0 else 4096
            context = min(context, MAX_NATIVE_CONTEXT)
            manifest["models"][identity] = dict(
                id=identity,
                name=repo + " · " + Path(filename).name,
                kind="text",
                format=row["format"],
                source_repo=row["repo"],
                task=row.get("task"),
                base_model=row["base_model"],
                revision=revision,
                harnesses=["strata"] if row["format"] == "strata" else ["llama", "ollama"],
                required=list(files),
                model=path,
                context=min(4096, context),
                native_context=context,
                max_context=context,
                quant=Path(filename).stem,
                architecture=arch,
                parameters=row.get("parameters"),
            )
        write_json(library.hub_manifest_path(), manifest)
    return result


def adapters(model):
    sources = _sources(model)
    manifest = library.hub_manifest()
    return [
        dict(
            row,
            selected=manifest["selected"].get(model) == identity,
            verified=library.verified(row["path"], manifest["assets"][row["path"]]),
        )
        for identity, row in manifest["adapters"].items()
        if row["base_model"].casefold() in {s.casefold() for s in sources}
    ]


def _compatible_adapter(model, identity, manifest):
    row = manifest["adapters"].get(identity)
    if not row or row["base_model"].casefold() not in {s.casefold() for s in _sources(model)}:
        raise ValueError("Adapter requires its exact declared base model")
    if not library.verified(row["path"], manifest["assets"][row["path"]]):
        raise ValueError("Adapter verification expired. Download it again to verify its bytes.")
    return row


def selected_adapter(model):
    manifest = library.hub_manifest()
    identity = manifest["selected"].get(model)
    return _compatible_adapter(model, identity, manifest) if identity else None


def select_adapter(model, adapter_or_none):
    library.model_by_id(model)
    with library.lock():
        manifest = library.hub_manifest()
        if adapter_or_none:
            _compatible_adapter(model, adapter_or_none, manifest)
            manifest["selected"][model] = adapter_or_none
        else:
            manifest["selected"].pop(model, None)
        write_json(library.hub_manifest_path(), manifest)
    return dict(
        model=model,
        adapter=adapter_or_none,
        message="Adapter selected" if adapter_or_none else "Adapter detached",
    )
