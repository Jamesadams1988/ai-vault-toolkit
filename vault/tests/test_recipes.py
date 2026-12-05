"""Offline checks for engine compatibility, recipe identity, trials and launch locks."""

from contextlib import ExitStack
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import engines
import instances
import library
import recipes
import strata_runtime


class RecipeTests(unittest.TestCase):
    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        self.root = Path(self.stack.enter_context(TemporaryDirectory()))
        self.model = dict(
            id="m",
            kind="text",
            model="m.gguf",
            harnesses=["llama", "ollama"],
            required=["m.gguf"],
            max_context=128,
        )
        self.hw = dict(
            backend="cpu",
            reserve_mib=4096,
            host_available_bytes=8 * 1024**3,
            host_total_bytes=8 * 1024**3,
        )
        self.files = {"m.gguf": dict(size=4096, sha256="a" * 64)}
        for name, value in (
            ("assets", self.files),
            ("model_by_id", self.model),
            ("hardware", self.hw),
            ("allocatable", self.hw),
            ("instances", []),
            ("selected_adapter", None),
            ("verified", True),
            ("installed", True),
            ("runtime_version", "1.0"),
        ):
            self.stack.enter_context(patch.object(recipes, name, return_value=value))
        for mod in (recipes, instances, library):
            self.stack.enter_context(patch.object(mod, "STATE", self.root / "state"))

    def test_selects_measured_winner_and_scopes_recipe_to_adapter(self):
        def measure(model, config, available, active, timeout):
            self.assertEqual(config["context"], 128)
            return dict(
                evidence="short-prompt",
                gpu_required_mib=0,
                host_required_bytes=12345,
                elapsed_seconds=1,
                tokens_per_second=config["batch"],
            )

        with patch.object(recipes, "trial", side_effect=measure):
            result = recipes.optimize("m", "llama", 512)
        self.assertEqual(result["recommended"], "llama")
        self.assertEqual(result["recipes"][0]["profile"]["batch"], 256)
        self.assertTrue(recipes.options("m")["engines"][0]["optimized"])
        with patch.object(
            recipes,
            "selected_adapter",
            return_value=dict(
                id="lora", path="adapter.gguf", size=1024, sha256="f" * 64
            ),
        ):
            opts = recipes.options("m")["engines"]
            self.assertFalse(opts[0]["optimized"])
            self.assertFalse(opts[1]["available"])
            config = next(
                recipes.candidates(
                    self.model, opts[0], recipes.selected_adapter("m"), self.hw, 128
                )
            )
            with (
                patch.object(engines, "installed", return_value=True),
                patch.object(engines, "binary", return_value="llama-server"),
            ):
                argv = engines.command(self.model, "llama", config, 8088)
            self.assertEqual(Path(argv[argv.index("--lora") + 1]).name, "adapter.gguf")
            self.assertIn("--no-kv-offload", argv)
        self.assertTrue(recipes.options("m")["engines"][0]["optimized"])

    def test_expired_adapter_receipt_keeps_options_and_blocks_launch(self):
        with patch.object(
            recipes,
            "selected_adapter",
            side_effect=ValueError("Adapter verification expired."),
        ):
            opts = recipes.options("m")
            self.assertTrue(
                all(
                    not row["available"] and "detach" in row["reason"]
                    for row in opts["engines"]
                )
            )
            with self.assertRaisesRegex(ValueError, "detach"):
                recipes.optimize("m", "llama")
            with self.assertRaises(ValueError):
                recipes.run("m", "llama")

    def test_failed_trials_publish_no_recipe(self):
        with patch.object(recipes, "trial", side_effect=ValueError("bad architecture")):
            result = recipes.optimize("m", "llama")
        self.assertIn("bad architecture", result["error"])
        self.assertFalse(recipes.options("m")["engines"][0]["optimized"])

    def test_tuning_lock_leaves_controller_lock_available(self):
        with instances.performance_lock(tuning=True), library.lock():
            with self.assertRaisesRegex(ValueError, "optimization is in progress"):
                with instances.performance_lock():
                    self.fail("concurrent start")
        with instances.performance_lock(), instances.performance_lock():
            pass

    def test_vulkan_visibility_needs_no_nvidia_tool(self):
        with (
            patch.object(
                instances,
                "hardware",
                return_value=dict(backend="nvidia", gpu_api="vulkan"),
            ),
            patch.object(instances, "smi", side_effect=AssertionError),
            patch.object(instances, "gpu_id", return_value="2"),
        ):
            self.assertEqual(
                instances.engine_environment("llama", {}, 8088)[
                    "GGML_VK_VISIBLE_DEVICES"
                ],
                "2",
            )

    def test_strata_pack_fit_respects_backend_headroom_and_placement(self):
        row = dict(filename="Qwen4-35B-A3B-Ultra.strata", size=28_078_309_376)
        hw = dict(
            backend="nvidia", free_mib=12 * 1024, host_available_bytes=12 * 1024**3
        )
        self.assertEqual(strata_runtime.discovery_fit(row, hw)["placement"], "disk")
        self.assertFalse(
            strata_runtime.discovery_fit(row, dict(hw, backend="cpu"))["fits"]
        )
        self.assertFalse(
            strata_runtime.discovery_fit(row, dict(hw, backend="amd"))["fits"]
        )
        self.assertFalse(
            strata_runtime.discovery_fit(dict(row, filename="not-a-pack.strata"), hw)[
                "fits"
            ]
        )
        self.assertFalse(
            strata_runtime.discovery_fit(row, dict(hw, free_mib=8 * 1024))["fits"]
        )

    def test_active_strata_instance_keeps_its_matching_recipe(self):
        model = dict(
            self.model, model="Qwen4-35B-A3B-Compact.strata", harnesses=["strata"]
        )
        hw = dict(self.hw, backend="nvidia", free_mib=16000)
        rows, _ = recipes._options(model, hw)
        stamp = rows[0]["signature"]
        recipes.write_json(
            self.root / "state/recipes" / (stamp + ".json"),
            {"profile": {"id": "winner"}, "measurement": {"tokens_per_second": 3}},
        )
        active = dict(
            id="primary",
            model="m",
            harness="strata",
            active=True,
            profile=dict(id="winner"),
        )
        with patch.object(recipes, "instances", return_value=[active]):
            row = recipes._options(model, dict(hw, free_mib=5000))[0][0]
        self.assertTrue(row["optimized"] and row["available"])
        self.assertFalse(row["can_optimize"])
        idle = recipes._options(model, dict(hw, free_mib=5000))[0][0]
        self.assertFalse(idle["available"])

    def test_vault_llama_discovery_and_loader_are_specific_to_selected_build(self):
        data = self.root / "data"
        original = data / "ai-vault/runtime/llama"
        staged = self.root / "custom-vault"
        paths = {}
        for key, name in engines.LLAMA_BUILDS.items():
            directory = original / name
            directory.mkdir(parents=True)
            exe = directory / "llama-server"
            exe.touch(mode=0o700)
            (directory / "libggml-cuda.so").touch()
            loader = directory.parent / (
                "cudart-" + directory.name + "-bin-ubuntu-cuda-12.8-x64"
            )
            loader.mkdir()
            (loader / "libcudart.so.12").touch()
            paths[key] = (exe, loader)
        env = {
            "XDG_DATA_HOME": str(data),
            "PATH": "",
            "AI_VAULT_LLAMA_SERVER": "",
            "AI_VAULT_QWEN4_SERVER": "",
        }
        with patch.dict(engines.os.environ, env), patch.object(engines, "ROOT", staged):
            general, cuda = paths["general"]
            self.assertEqual(engines.llama_server("northcua-nano"), str(general))
            self.assertEqual(
                engines.llama_server("qwen4-35b-iq2-xs"), str(paths["qwen4"][0])
            )
            self.assertEqual(
                engines.llama_server({"id": "hf-test", "architecture": "qwen4exp"}),
                str(paths["qwen4"][0]),
            )
            self.assertEqual(
                engines.llama_server({"id": "hf-test", "architecture": "inkling2"}),
                str(paths["inkling"][0]),
            )
            self.assertEqual(
                engines.llama_library_path(
                    str(general), str(paths["qwen4"][1]) + ":/custom"
                ),
                ":".join((str(general.parent), str(cuda), "/custom")),
            )
            with patch.dict(
                engines.os.environ, {"PATH": str(paths["inkling"][0].parent)}
            ):
                self.assertEqual(engines.llama_server(), str(paths["inkling"][0]))
            with patch.dict(
                engines.os.environ, {"AI_VAULT_LLAMA_SERVER": "/does-not-exist"}
            ):
                self.assertIsNone(engines.llama_server())
            with patch.dict(
                engines.os.environ,
                {
                    "AI_VAULT_LLAMA_SERVER": str(paths["general"][0]),
                    "AI_VAULT_QWEN4_SERVER": str(paths["qwen4"][0]),
                },
            ):
                self.assertEqual(
                    engines.llama_server("qwen4-35b-iq2-xs"), str(paths["qwen4"][0])
                )
