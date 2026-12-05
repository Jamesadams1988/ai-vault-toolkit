"""Use small, real files to exercise imported libraries and account for unavailable storage."""

import hashlib
import json
import sys
import unittest
from argparse import Namespace
from contextlib import ExitStack
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import instances
import library
import storage
from asset_transfer import partial_name


class StorageTests(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        tmp = Path(stack.enter_context(TemporaryDirectory()))
        self.root = tmp / "controller"
        self.folder = tmp / "library"
        self.target = self.folder / "models/test.gguf"
        self.target.parent.mkdir(parents=True)
        self.target.write_bytes(b"model")
        self.name = "models/test.gguf"
        self.asset = {"size": 5, "sha256": hashlib.sha256(b"model").hexdigest()}
        self.model = {"id": "test", "required": [self.name]}
        self.profile = {
            "id": "test-recipe",
            "model": "test",
            "context": 8192,
            "sessions": 2,
        }
        for module, name, value in (
            (library, "ROOT", self.root),
            (library, "STATE", self.root / "state"),
            (instances, "STATE", self.root / "state"),
        ):
            stack.enter_context(patch.object(module, name, value))
        for name, value in (
            ("assets", {self.name: self.asset}),
            ("catalog", [self.model]),
            ("model_by_id", self.model),
            ("presets", [self.profile]),
        ):
            stack.enter_context(patch.object(library, name, return_value=value))

    def test_loose_models_group_by_declared_task_and_architecture(self):
        members = {"models/weights.safetensors": 30}
        directory = self.folder / "loose"
        (directory / "models").mkdir(parents=True)
        cfg = directory / "models/config.json"
        cfg.write_text('{"architectures":["AcmeForCausalLM"]}')
        self.assertEqual(storage.local_task(directory, members), "text-generation")
        (directory / "models/README.md").write_text("---\npipeline_tag: text-to-video\n---\nModel card")
        self.assertEqual(storage.local_task(directory, members), "text-to-video")
        self.assertIsNone(storage.local_task(directory / "empty", members))

    def import_archive(self):
        self.target.with_name("test.gguf.verified.json").write_text(
            json.dumps(dict(self.asset, mtime_ns=self.target.stat().st_mtime_ns))
        )
        storage.update(
            Namespace(
                operation="add-library", path=str(self.folder), local_measurements=False
            )
        )

    def test_archive_receipt_requires_independent_first_launch_verification(self):
        self.target.write_bytes(b"other")
        self.import_archive()
        self.assertTrue(library.verified(self.name, self.asset))
        self.assertFalse(library.locally_verified(self.name, self.asset))
        with self.assertRaisesRegex(ValueError, "mismatch"):
            library.verify("test")
        self.target.write_bytes(b"model")
        library.verify("test")
        self.assertTrue(library.locally_verified(self.name, self.asset))
        self.assertFalse((self.root / self.name).exists())

    def test_new_destination_preserves_previous_files_and_detects_disconnected_library(
        self,
    ):
        self.import_archive()
        new = self.folder.parent / "downloads"
        storage.update(Namespace(operation="set-downloads", path=str(new)))
        partial = new / self.name
        partial.parent.mkdir()
        partial.write_bytes(b"p")
        self.assertEqual(storage.file_path(self.name), self.target)
        self.assertEqual(storage.downloaded_bytes(self.name, self.asset), 5)
        self.folder.rename(self.folder.with_name("unmounted"))
        partial.unlink()
        row = storage.model_location(dict(self.model, total_bytes=5), 0, False)
        self.assertEqual(row["library_state"], "offline")
        self.assertTrue(row["installed"])
        (partial.parent / partial_name(partial.name, self.asset["sha256"])).write_bytes(
            b"abc"
        )
        self.assertEqual(storage.downloaded_bytes(self.name, self.asset), 3)
        new.rename(new.with_name("disconnected"))
        with self.assertRaisesRegex(ValueError, "Reconnect"):
            library.download_root(write=True)
        self.assertIsNone(storage.summary()["disk_free_bytes"])

    def test_split_engine_bundle_survives_destination_change(self):
        self.import_archive()
        second = self.root / "models/other.file"
        second.parent.mkdir(parents=True)
        second.write_bytes(b"second")
        folder = storage.bundle_directory(
            {"required": [self.name, "models/other.file"]}
        )
        self.assertEqual((folder / "test.gguf").resolve(), self.target.resolve())
        self.assertEqual((folder / "other.file").resolve(), second.resolve())

    def test_archive_registration_cannot_follow_replaced_source_outside_library(self):
        self.import_archive()
        stray = self.root / "other.gguf"
        stray.write_bytes(b"other")
        self.target.unlink()
        self.target.symlink_to(stray)
        self.assertFalse(library.verified(self.name, self.asset))
        self.assertNotEqual(storage.file_path(self.name).resolve(), stray.resolve())

    def test_measurements_bind_to_exact_runtime_and_exclude_unmeasured_evidence(self):
        manifests = self.folder / "manifests"
        manifests.mkdir()
        profile = dict(
            self.profile,
            gpu_required_mib=500,
            mean_decode_tps=9.7,
            aggregate_tps=13.5,
            evidence="full-context",
        )
        for changes, expected in (
            ({"cpu_ffn_layers": 5}, False),
            ({"evidence": "bounded-by-tested-profile"}, False),
            ({"notes": "private text"}, True),
        ):
            (manifests / "profiles.json").write_text(
                json.dumps({"profiles": [dict(profile, **changes)]})
            )
            result = storage.archived_profiles(self.folder, {self.name})
            self.assertEqual(bool(result), expected)
            if expected:
                self.assertEqual(result["test-recipe"]["aggregate_tps"], 13.5)
                self.assertEqual(result["test-recipe"]["mean_decode_tps"], 9.7)
                self.assertNotIn("notes", result["test-recipe"])

    def test_external_shards_and_ollama_blobs_include_incomplete_and_disconnected_weights(
        self,
    ):
        model = self.folder / "NewModel"
        model.mkdir()
        (model / "config.json").write_text("{}")
        (model / "model-00001-of-00002.safetensors").write_bytes(b"first")
        (model / "model.safetensors.index.json").write_text(
            json.dumps(
                {
                    "weight_map": {
                        "tensor1": "model-00001-of-00002.safetensors",
                        "tensor2": "model-00002-of-00002.safetensors",
                    }
                }
            )
        )
        registry = self.folder / "manifests/registry/library/widget"
        registry.mkdir(parents=True)
        blob = self.folder / "blobs" / ("sha256-" + "a" * 64)
        blob.parent.mkdir()
        blob.write_bytes(b"weight")
        (registry / "latest").write_text(
            json.dumps(
                {
                    "layers": [
                        {
                            "mediaType": "application/vnd.ollama.image.model",
                            "digest": "sha256:" + "a" * 64,
                            "size": 6,
                        }
                    ]
                }
            )
        )
        storage.update(
            Namespace(
                operation="add-library", path=str(self.folder), local_measurements=False
            )
        )
        rows = {r["name"]: r for r in storage.external_models()}
        self.assertEqual(rows["NewModel"]["library_state"], "partial")
        self.assertEqual(rows["widget:latest"]["bytes"], 6)
        self.assertFalse(rows["widget:latest"]["ready"])
        self.folder.rename(self.folder.with_name("disconnected"))
        self.assertTrue(
            all(r["library_state"] == "offline" for r in storage.external_models())
        )

    def test_unload_cleanup_requires_owned_scratch_and_preserves_model_output(self):
        scratch = library.STATE / "runtime-temp/alpha"
        output = self.folder / "result.wav"
        output.touch()
        scratch.mkdir(parents=True)
        (scratch / "partial.tmp").touch()
        with (
            patch.object(
                instances,
                "instances",
                return_value=[{"id": "alpha", "scratch_managed": True}],
            ),
            patch.object(instances.subprocess, "run"),
        ):
            instances.stop_locked("alpha")
            self.assertTrue(scratch.exists())
            storage.update(Namespace(operation="cleanup-on-unload", value="on"))
            instances.stop_locked("alpha")
            self.assertFalse(scratch.exists())
            self.assertTrue(output.exists())
            scratch.symlink_to(self.folder, target_is_directory=True)
            instances.stop_locked("alpha")
            self.assertTrue(output.exists())


if __name__ == "__main__":
    unittest.main()
