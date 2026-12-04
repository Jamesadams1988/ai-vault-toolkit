"""Public release invariants, local admission checks and receipt invalidation."""

import hashlib
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import boundary_search
import instances
import library
import resources
from profiles import validate
from qwen4 import QWEN4_MODELS, qwen4_command


class PublicRuntimeTests(unittest.TestCase):
    def test_all_presets_resolve_and_validate(self):
        models = {m["id"]: m for m in library.catalog()}
        names = set()
        for p in library.presets():
            self.assertNotIn(p["id"], names)
            names.add(p["id"])
            self.assertIn(p["model"], models)
            measured = dict(
                p,
                gpu_required_mib=0 if p.get("cpu_only") else 8192,
                host_required_bytes=1024**3,
            )
            validate(measured)
            if p["model"] in QWEN4_MODELS:
                args = qwen4_command(
                    "llama-server", "fixture.gguf", p["model"], measured, 8088
                )
                self.assertIn("--metrics", args)
                self.assertEqual(
                    args[args.index("--ctx-size") + 1],
                    str(p["sessions"] * p["context"]),
                )
        self.assertEqual({p["model"] for p in library.presets()}, set(models))

    def test_all_comfy_nodes_link_and_aliases_resolve(self):
        assets = library.read(library.DATA / "assets.json")
        aliases = library.read(library.DATA / "comfy-assets.json")
        for alias, name in aliases.items():
            self.assertFalse(Path(alias).is_absolute())
            self.assertIn(name, assets)
        for m in library.catalog():
            for name in m["required"]:
                self.assertIn(name, assets)
            if "comfy" not in m["harnesses"]:
                continue
            graph = library.read(library.DATA / "workflows" / (m["id"] + ".json"))
            for node in graph.values():
                for field, value in node["inputs"].items():
                    if isinstance(value, list):
                        self.assertIn(value[0], graph)
                    if field in (
                        "unet_name",
                        "vae_name",
                        "clip_name",
                        "clip_name1",
                        "clip_name2",
                        "ckpt_name",
                        "lora_name",
                    ):
                        self.assertTrue(
                            any(
                                Path(alias).name == value and target in m["required"]
                                for alias, target in aliases.items()
                            )
                        )

    def test_verification_invalidates_same_size_replacement(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            f = root / "weights.gguf"
            f.write_bytes(b"fixture")
            asset = dict(size=7, sha256=hashlib.sha256(b"fixture").hexdigest())
            real_read = library.read

            def fixture_read(path):
                if path.name == "assets.json":
                    return {f.name: asset}
                return real_read(path)

            with (
                patch.object(library, "ROOT", root),
                patch.object(library, "STATE", root / "state"),
                patch.object(library, "read", fixture_read),
                patch.object(
                    library, "model_by_id", return_value={"required": [f.name]}
                ),
            ):
                library.verify("fixture")
                self.assertTrue(library.verified(f.name, asset))
                new = root / "replacement"
                new.write_bytes(b"changed")
                new.replace(f)
                self.assertFalse(library.verified(f.name, asset))
                with self.assertRaisesRegex(ValueError, "SHA-256"):
                    library.verify("fixture")

    def test_reserves_only_unallocated_memory_and_denies_missing_gpu(self):
        row = dict(
            active=True,
            pid=99,
            profile=dict(gpu_required_mib=8192, host_required_bytes=4 * 1024**3),
        )
        observed = dict(free_mib=16384, host_available_bytes=10 * 1024**3)
        with patch.object(resources, "host_anon_by_pid", return_value={99: 1024**3}):
            available = resources.available_after_reservations(
                observed, [row], {99: 2048}
            )
        self.assertEqual(available["free_mib"], 10240)
        self.assertEqual(available["host_available_bytes"], 7 * 1024**3)
        self.assertTrue(resources.fit({"gpu_required_mib": 6144}, available)["fits"])
        self.assertFalse(resources.fit({"gpu_required_mib": 6145}, available)["fits"])
        self.assertFalse(resources.fit({"gpu_required_mib": 4096}, {})["fits"])

    def test_reuse_requires_matching_ready_instance_and_preserves_reserve(self):
        p = dict(id="current", gpu_required_mib=6144)
        row = dict(
            id="app",
            model="fixture",
            profile=p,
            ready=True,
            active=True,
            pid=99,
            gpu="0",
        )
        with (
            patch.object(instances, "gpu_by_pid", return_value={99: 2048}),
            patch.object(instances, "gpu_id", return_value="0"),
            patch.object(instances, "hardware", return_value={"free_mib": 8192}),
        ):
            self.assertTrue(instances.admission("fixture", p, [row], "app")["fits"])
            self.assertFalse(instances.admission("fixture", p, [row])["fits"])
            with self.assertRaises(ValueError):
                instances.admission("other", p, [row], "app")

    def test_calibration_updates_only_local_budget_and_round_trips(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            with (
                patch.object(library, "ROOT", root),
                patch.object(library, "STATE", root / "state"),
            ):
                model = "qwen38-27b"
                identity = "qwen38-27b-1x32768-q4_0-g55-context"
                self.assertNotIn(
                    "gpu_required_mib", library.profile_for(model, identity)
                )
                library.calibrate(model, identity, 8192, 2048)
                result = library.profile_for(model, identity)
                self.assertEqual(result["gpu_required_mib"], 8192)
                self.assertEqual(result["host_required_bytes"], 2 * 1024**3)
                library.calibrate(model, identity, 8400, 2500)
                self.assertEqual(
                    len(library.read(root / "manifests/profiles.json")["profiles"]), 1
                )

    def test_boundary_search_preserves_pass_and_failure(self):
        result = boundary_search.search_boundary(64, lambda count: count <= 11)
        self.assertEqual(result["largest_passed"], 11)
        self.assertEqual(result["smallest_failed"], 12)
