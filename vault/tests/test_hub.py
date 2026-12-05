"""Hub discovery, immutable downloads and offline adapter selection."""

import hashlib
import io
import json
import os
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, unquote, urlsplit

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import library

try:
    import hub
except ModuleNotFoundError:
    hub = None

REV = "a" * 40
MODEL = "fixture/tiny-gguf"
ADAPTER = "fixture/tiny-lora"
BASE = "fixture/Exact-Instruct"
STRATA = "strata-engine/Qwen4-35B-A3B-Strata"
PLE = "Qwen4-35B-A3B-PLE-Q4.gguf"
PACK = "Qwen4-35B-A3B-Compact.strata"
TOKENIZER = [
    "tokenizer/" + s
    for s in ("tokenizer.json", "tokenizer_config.json", "chat_template.jinja", "generation_config.json")
]


def gguf(kind):
    def string(value):
        return struct.pack("<Q", len(value)) + value.encode()

    fields = {"general.type": kind, "general.architecture": "llama"}
    if kind == "adapter":
        fields["adapter.type"] = "lora"
    return (
        b"GGUF"
        + struct.pack("<IQQ", 3, 1, len(fields))
        + b"".join(string(k) + struct.pack("<I", 8) + string(v) for k, v in fields.items())
    )


def sibling(name, data, git=False):
    digest = hashlib.sha256(data).hexdigest()
    blob = hashlib.sha1(b"blob " + str(len(data)).encode() + b"\x00" + data).hexdigest()
    row = dict(rfilename=name, size=len(data), blobId=blob)
    if not git:
        row["lfs"] = dict(size=len(data), sha256=digest)
    return row


class Reply(io.BytesIO):
    status = 200
    headers = {}


class HubTests(unittest.TestCase):
    def setUp(self):
        self.assertIsNotNone(hub, "Hub model discovery is missing")
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name) / "vault"
        self.enterContext(patch.object(library, "ROOT", root))
        self.enterContext(patch.object(library, "STATE", root / "state"))
        self.contents = {}
        self.details = {}
        self.add_repo(
            MODEL,
            "quantized",
            {
                "tiny.Q4_K_M.gguf": gguf("model"),
                "mmproj.gguf": b"projection",
                "tiny-00001-of-00002.gguf": b"part",
                "unsafe/../part.gguf": b"unsafe",
            },
        )
        self.add_repo(
            ADAPTER,
            "adapter",
            {
                "weights-lora.gguf": gguf("adapter"),
                "adapter_model.safetensors": b"export",
                "merged-lora.gguf": gguf("model"),
            },
        )
        self.details[ADAPTER]["pipeline_tag"] = "summarization"
        self.urls = []
        self.enterContext(patch.object(hub, "public_open", self.request))

    def add_repo(self, repo, relation, files):
        self.details[repo] = dict(
            id=repo,
            sha=REV,
            gated=False,
            private=False,
            pipeline_tag="text-generation",
            tags=["gguf", f"base_model:{relation}:{BASE}"],
            gguf={"architecture": "llama", "context_length": 4096},
            siblings=[sibling(n, d, git=n in TOKENIZER) for n, d in files.items()],
        )
        for name, data in files.items():
            self.contents[(repo, name)] = data

    def request(self, req):
        url = urlsplit(req.full_url)
        self.urls.append(url)
        if url.path == "/api/models":
            return Reply(json.dumps(list(self.details.values())).encode())
        if url.path.startswith("/api/models/"):
            repo, _, revision = url.path.removeprefix("/api/models/").partition("/revision/")
            if revision:
                self.assertEqual(revision, REV)
            self.assertEqual(parse_qs(url.query).get("blobs"), ["true"])
            return Reply(json.dumps(self.details[repo]).encode())
        repo, _, target = url.path.strip("/").partition("/resolve/")
        rev, _, filename = target.partition("/")
        self.assertEqual(rev, REV)
        return Reply(self.contents[(repo, unquote(filename))])

    def model(self):
        return hub.download(MODEL, "tiny.Q4_K_M.gguf", "model", revision=REV)["id"]

    def test_search_selects_immutable_complete_model_files(self):
        rows = hub.search("tiny", "model")
        self.assertEqual([r["filename"] for r in rows], ["tiny.Q4_K_M.gguf"])
        row = rows[0]
        self.assertEqual(row["revision"], REV)
        self.assertEqual(row["size"], len(gguf("model")))
        self.assertEqual(row["base_model"], BASE)
        self.assertEqual(row["format"], "gguf")
        self.assertTrue(row["downloadable"])
        self.assertFalse(library.ROOT.exists())

    def test_remote_adapter_search_validates_headers_and_pinned_base(self):
        rows = hub.search("", "adapter", remote_base=(MODEL, REV), filters={"sort": "likes"})
        choices = {row["filename"]: row for row in rows}
        self.assertTrue(choices["weights-lora.gguf"]["compatible"])
        self.assertFalse(choices["merged-lora.gguf"]["downloadable"])
        self.assertFalse(choices["adapter_model.safetensors"]["verified_peft_lora"])
        queries = [parse_qs(url.query) for url in self.urls if url.path == "/api/models"]
        self.assertTrue(all(q["sort"] == ["likes"] for q in queries))
        self.assertTrue(any("base_model:adapter:" + BASE in q["filter"] for q in queries))

    def test_selected_tasks_are_unioned_and_ranked_before_inspection(self):
        video = "fixture/video"
        other = "fixture/image"
        for repo, task, count in ((video, "text-to-video", 20), (other, "text-to-image", 75)):
            self.add_repo(repo, "quantized", {"model.safetensors": b"fixture"})
            self.details[repo].update(pipeline_tag=task, downloads=count)
        self.details[MODEL]["downloads"] = 10
        rows = hub.search("", "model", browse_cards=True, limit=2,
                          filters={"task":"text-generation,text-to-video", "license":"mit"})
        self.assertEqual([row["repo"] for row in rows], [video, MODEL])
        queries = [parse_qs(u.query)["filter"] for u in self.urls if u.path == "/api/models"]
        self.assertEqual({tuple(sorted(q)) for q in queries},
                         {("license:mit","text-generation"), ("license:mit","text-to-video")})

    def test_facets_and_unrunnable_model_cards_can_be_inspected(self):
        repo = "fixture/vision-model"
        self.add_repo(repo, "quantized", {"unet/model.safetensors": b"unet"})
        self.details[repo]["pipeline_tag"] = "text-to-image"
        rows = hub.search("", "model", browse_cards=True,
                          filters={"task": "text-to-image", "library": "diffusers", "license": "mit",
                                   "language": "fr", "author": "fixture", "sort": "lastModified"})
        card = next(row for row in rows if row["repo"] == repo)
        self.assertEqual(card["revision"], REV)
        self.assertFalse(card["downloadable"])
        query = parse_qs(next(url.query for url in self.urls if url.path == "/api/models"))
        self.assertEqual(set(query["filter"]), {"text-to-image", "diffusers", "license:mit", "fr"})
        self.assertEqual(query["author"], ["fixture"])

    def test_inspector_separates_published_context_and_dense_decode_bound(self):
        import hub_inspector
        hardware = {"total_mib": 4096, "device_name": "Fixture GPU"}
        png = b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR" + struct.pack(">II", 120, 80)
        config = json.dumps({"text_config": {"max_position_embeddings": 65536}}).encode()
        self.add_repo(MODEL, "quantized", {"tiny.Q4_K_M.gguf": gguf("model"), "config.json": config, "sample.png": png})
        self.details[MODEL]["gguf"].pop("context_length")
        with patch("finder.snapshot", return_value=hardware), patch.object(hub_inspector, "bandwidth", return_value=512):
            info = hub_inspector.inspect(MODEL, REV, "tiny.Q4_K_M.gguf")
        self.assertEqual(info["context_length"], 65536)
        self.assertEqual(info["quantizations"], ["Q4_K_M"])
        self.assertTrue(info["preview"].startswith("data:image/png;base64,"))
        self.assertEqual(info["estimated_tps"], round(512e9 / len(gguf("model")), 1))
        for arch, size in (("qwen3moe", 100), ("llama", 12 * 1024**3)):
            self.assertIsNone(hub_inspector.roofline(arch, size, hardware, 512))

    def test_verified_download_is_reusable_by_catalog_verification_and_profiles(self):
        identity = self.model()
        model = library.model_by_id(identity)
        path = model["model"]
        self.assertEqual((library.ROOT / path).read_bytes(), gguf("model"))
        self.assertTrue(library.verified(path, library.assets()[path]))
        self.assertEqual(library.assets()[path]["revision"], REV)
        self.assertEqual(model["harnesses"], ["llama", "ollama"])
        self.assertEqual(library.verify(identity)["model"], identity)
        self.assertEqual(library.profile_for(identity)["context"], 4096)
        self.assertEqual(hub.download_catalog(identity)["model"], identity)
        self.assertEqual(self.model(), identity)
        self.assertEqual(len([m for m in library.catalog() if m["id"] == identity]), 1)

    def test_supported_weights_with_spaces_use_a_pinned_encoded_url(self):
        name = "Q4/Model 1 (чат).gguf"
        self.add_repo(MODEL, "quantized", {name: gguf("model")})
        model = hub.download(MODEL, name, "model", revision=REV)
        self.assertEqual((library.ROOT / model["path"]).read_bytes(), gguf("model"))
        self.assertTrue(any("%20" in url.path for url in self.urls))

    def test_lora_architecture_must_match_when_base_metadata_is_available(self):
        model = self.model()
        data = gguf("adapter").replace(b"llama", b"bert2")
        self.add_repo(ADAPTER, "adapter", {"mismatch.gguf": data})
        with self.assertRaisesRegex(ValueError, "architecture"):
            hub.download(ADAPTER, "mismatch.gguf", "adapter", base=model, revision=REV)
        self.assertEqual(hub.adapters(model), [])

    def test_corruption_or_revision_drift_cannot_register(self):
        self.contents[(MODEL, "tiny.Q4_K_M.gguf")] = b"x" * len(gguf("model"))
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            self.model()
        self.details[MODEL]["sha"] = "b" * 40
        with self.assertRaisesRegex(ValueError, "revision"):
            self.model()
        self.assertFalse(any(m.get("source_repo") == MODEL for m in library.catalog()))

    def test_hub_base_filter_preserves_upstream_repository_case(self):
        identity = self.model()
        hub.search("tiny", "adapter", base=identity)
        filters = [
            tag
            for url in self.urls
            if url.path == "/api/models"
            for tag in parse_qs(url.query)["filter"]
        ]
        self.assertIn("base_model:adapter:fixture/Exact-Instruct", filters)

    def test_verified_lora_selection_is_offline_and_fails_closed_after_tamper(self):
        identity = self.model()
        rows = hub.search(ADAPTER, "adapter", base=identity)
        export = next(r for r in rows if r["format"] == "safetensors")
        self.assertFalse(export["downloadable"])
        self.assertIn("GGUF", export["reason"])
        row = hub.download(ADAPTER, "weights-lora.gguf", "adapter", base=identity, revision=REV)
        self.assertIsNone(hub.selected_adapter(identity))
        with patch.object(hub, "public_open", side_effect=AssertionError("unexpected request")):
            self.assertEqual(hub.select_adapter(identity, row["id"])["adapter"], row["id"])
            self.assertEqual(hub.selected_adapter(identity)["path"], row["path"])
            self.assertTrue(hub.adapters(identity)[0]["selected"])
            (library.ROOT / row["path"]).write_bytes(b"corrupt")
            with self.assertRaisesRegex(ValueError, "verif"):
                hub.selected_adapter(identity)
            self.assertIsNone(hub.select_adapter(identity, None)["adapter"])

    def test_peft_adapter_converts_offline_from_pinned_base_and_reuses_receipt(self):
        identity = self.model()
        config = json.dumps(dict(peft_type="LORA", base_model_name_or_path=BASE)).encode()
        self.add_repo(
            ADAPTER, "adapter", {"adapter_config.json": config, "adapter_model.safetensors": b"weights"}
        )
        self.add_repo(BASE, "quantized", {"config.json": b'{"model_type":"llama"}'})
        script = Path(self.temp.name) / "convert_lora_to_gguf.py"
        script.write_text(
            "import sys, os, json, pathlib\n"
            "p=pathlib.Path(sys.argv[-1]); assert (p/'adapter_model.safetensors').read_bytes()==b'weights'\n"
            "assert (p/'adapter_config.json').is_file() and os.environ['HF_HUB_OFFLINE']=='1'\n"
            "assert json.loads((pathlib.Path(sys.argv[sys.argv.index('--base')+1])/'config.json').read_bytes())['model_type']=='llama'\n"
            f"pathlib.Path(sys.argv[sys.argv.index('--outfile')+1]).write_bytes({gguf('adapter')!r})\n"
        )
        with patch.dict(os.environ, AI_VAULT_LORA_CONVERTER=str(script)):
            row = hub.search(ADAPTER, "adapter", base=identity)[0]
            self.assertTrue(row["downloadable"])
            self.assertEqual(row["format"], "safetensors")
            received = hub.download(ADAPTER, row["filename"], "adapter", base=identity, revision=REV)
            self.assertEqual(received["format"], "gguf")
            self.assertEqual(received["source_format"], "safetensors")
            self.assertEqual(received["base_config"]["revision"], REV)
            self.assertEqual((library.ROOT / received["path"]).read_bytes(), gguf("adapter"))
            hub.select_adapter(identity, received["id"])
            self.assertEqual(
                hub.selected_adapter(identity)["sha256"], hashlib.sha256(gguf("adapter")).hexdigest()
            )
            script.write_text("raise RuntimeError('previous conversion must be reused')")
            self.assertEqual(
                hub.download(ADAPTER, row["filename"], "adapter", base=identity, revision=REV)["path"],
                received["path"],
            )

    def test_conflicting_peft_config_is_not_convertible(self):
        identity = self.model()
        config = json.dumps(dict(peft_type="LORA", base_model_name_or_path="fixture/Other")).encode()
        self.add_repo(
            ADAPTER, "adapter", {"adapter_config.json": config, "adapter_model.safetensors": b"weights"}
        )
        with patch.dict(os.environ, AI_VAULT_LORA_CONVERTER=__file__):
            row = hub.search(ADAPTER, "adapter", base=identity)[0]
            self.assertFalse(row["downloadable"])
            self.assertIn("base", row["reason"].lower())

    def test_cross_base_attachment_and_merged_model_in_adapter_repo_are_rejected(self):
        identity = self.model()
        with self.assertRaisesRegex(ValueError, "LoRA"):
            hub.download(ADAPTER, "merged-lora.gguf", "adapter", base=identity, revision=REV)
        row = hub.download(ADAPTER, "weights-lora.gguf", "adapter", base=identity, revision=REV)
        self.add_repo("fixture/another-GGUF", "quantized", {"b.gguf": gguf("model")})
        self.details["fixture/another-GGUF"]["tags"] = ["gguf", "base_model:quantized:fixture/Other"]
        other = hub.download("fixture/another-GGUF", "b.gguf", "model", revision=REV)["id"]
        with self.assertRaisesRegex(ValueError, "base"):
            hub.select_adapter(other, row["id"])
        with self.assertRaisesRegex(ValueError, "base"):
            hub.download(ADAPTER, "weights-lora.gguf", "adapter", base=other, revision=REV)

    def test_search_reports_only_missing_bytes_for_retry_or_repeated_download(self):
        first = hub.describe(MODEL, "tiny.Q4_K_M.gguf", "model", revision=REV)
        self.assertEqual(first["missing"], len(gguf("model")))
        directory = library.ROOT / "models/hub" / MODEL / REV
        directory.mkdir(parents=True)
        (directory / (".tiny.Q4_K_M.gguf." + first["sha256"][:16] + ".partial")).write_bytes(
            gguf("model")[:8]
        )
        self.assertEqual(
            hub.describe(MODEL, "tiny.Q4_K_M.gguf", "model", revision=REV)["missing"],
            len(gguf("model")) - 8,
        )
        self.model()
        self.assertEqual(hub.describe(MODEL, "tiny.Q4_K_M.gguf", "model", revision=REV)["missing"], 0)

    def test_peft_config_can_supply_a_missing_base_relation(self):
        identity = self.model()
        config = json.dumps(dict(peft_type="LORA", base_model_name_or_path=BASE)).encode()
        self.add_repo(
            ADAPTER, "adapter", {"adapter_config.json": config, "adapter_model.safetensors": b"weights"}
        )
        self.details[ADAPTER]["tags"] = ["peft"]
        self.add_repo(BASE, "quantized", {"config.json": b'{"model_type":"llama"}'})
        with patch.dict(os.environ, AI_VAULT_LORA_CONVERTER=__file__):
            row = hub.search(ADAPTER, "adapter", base=identity)[0]
            self.assertEqual(row["base_model"], BASE)
            self.assertTrue(row["downloadable"])

    def test_strata_bundle_pins_sidecars_and_never_lists_them_as_models(self):
        parts = {
            PACK: b"pack",
            PLE: b"weights",
            "Qwen4-35B-A3B-MTP.strata": b"unused",
            **{n: b"tokenizer" for n in TOKENIZER},
        }
        self.add_repo(STRATA, "quantized", parts)
        rows = hub.search(STRATA, "model")
        self.assertEqual([r["filename"] for r in rows], [PACK])
        self.assertEqual(rows[0]["total_bytes"], sum(map(len, parts.values())) - len(b"unused"))
        result = hub.download(STRATA, PACK, "model", revision=REV)
        model = library.model_by_id(result["id"])
        self.assertEqual(model["harnesses"], ["strata"])
        self.assertEqual(len(model["required"]), 6)
        self.assertEqual(library.verify(result["id"])["model"], result["id"])

    def test_plain_strata_search_finds_runnable_packs_and_suppresses_auxiliary_ggufs(self):
        files = {PACK: b"pack", PLE: b"weights", **{p: b"text" for p in TOKENIZER}}
        self.add_repo(STRATA, "quantized", files)
        self.add_repo(
            "other/Strata-fork",
            "quantized",
            {
                "token-embd-bf16.gguf": b"table",
                "Qwen-dense.gguf": b"dense",
                "auxiliary.gguf": b"part",
                "special.strata": b"part",
            },
        )
        self.details["other/Strata-fork"]["tags"].append("strata")
        rows = hub.search("strata", "model", limit=2)
        self.assertIn(PACK, [r["filename"] for r in rows])
        self.assertFalse(any(r["repo"] == "other/Strata-fork" for r in rows))

    def test_unsafe_or_mutable_inputs_fail_before_network(self):
        for repo, filename, revision in [
            ("../evil", "x.gguf", REV),
            (MODEL, "../x.gguf", REV),
            (MODEL, "x.gguf", "main"),
        ]:
            with self.assertRaises(ValueError):
                hub.download(repo, filename, "model", revision=revision)
        self.assertFalse(self.urls)


if __name__ == "__main__":
    unittest.main()
