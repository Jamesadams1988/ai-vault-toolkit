"""Allocation, preview and multi-instance restore contracts used by the desktop UI."""

from argparse import Namespace
from contextlib import ExitStack
from pathlib import Path
import os
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import dashboard
import instances
import library
import recipes
import resources


MIB = 1 << 20
GIB = 1 << 30


def service(identity, gpu, host=0, *, pid=0, device="0"):
    return dict(
        id=identity,
        model="model",
        harness="llama",
        active=True,
        pid=pid,
        gpu=device,
        profile=dict(
            id="p", model="model", gpu_required_mib=gpu, host_required_bytes=host
        ),
    )


class CapacityTests(unittest.TestCase):
    def sample(self, hw, rows, gpu=None, ram=None):
        with (
            patch.object(resources, "hardware", return_value=hw),
            patch.object(resources, "gpu_id", return_value="0"),
            patch.object(instances, "gpu_id", return_value="0"),
            patch.object(resources, "gpu_by_pid", return_value=gpu or {}),
            patch.object(resources, "host_anon_by_pid", return_value=ram or {}),
        ):
            return dashboard.sample(rows)[1:]

    def test_measured_and_promised_memory_are_separate_in_one_snapshot(self):
        hw = dict(
            backend="nvidia",
            gpu_api="nvidia-smi",
            total_mib=24576,
            used_mib=12800,
            free_mib=11776,
            host_total_bytes=64 * GIB,
            host_available_bytes=36 * GIB,
        )
        rows = [
            service("a", 8192, pid=50),
            service("b", 4096, pid=51),
            service("c", 2048, pid=52),
            service("other-gpu", 8192, device="1"),
        ]
        left, cap = self.sample(hw, rows, {50: 7600, 51: 3300, 52: 1900})
        self.assertEqual(cap["budget_mib"], 14336)
        self.assertEqual(cap["used_mib"], 12800)
        self.assertEqual(cap["available_mib"], 6144)
        self.assertEqual(cap["external_mib"], 0)
        self.assertEqual([r["observed_mib"] for r in rows], [7600, 3300, 1900, None])
        self.assertEqual(
            dashboard.projection({"gpu_required_mib": 6144}, left, cap)[
                "remaining_mib"
            ],
            0,
        )
        excess = dashboard.projection({"gpu_required_mib": 7168}, left, cap)
        self.assertEqual((excess["state"], excess["shortfall_mib"]), ("conflict", 1024))

    def test_host_limit_overrules_graphics_fit_and_unavailable_is_unknown(self):
        hw = dict(
            backend="nvidia",
            total_mib=16384,
            free_mib=15000,
            host_available_bytes=3 * GIB,
        )
        left, cap = self.sample(hw, [])
        view = dashboard.projection(
            {"gpu_required_mib": 512, "host_required_bytes": 3 * GIB}, left, cap
        )
        self.assertEqual((view["limiting_pool"], view["shortfall_mib"]), ("host", 2048))
        self.assertEqual(dashboard.projection(None, left, cap)["state"], "unknown")
        left, cap = self.sample(dict(backend="amd", host_available_bytes=6 * GIB), [])
        self.assertIsNone(cap["available_mib"])
        self.assertEqual(
            dashboard.projection({"gpu_required_mib": 512}, left, cap)["state"],
            "unknown",
        )

    def test_missing_pid_reading_is_not_zero_and_do_not_oversell_unknown_capacity(self):
        rows = [service("one", 2048, pid=15)]
        hw = dict(backend="amd", total_mib=8192, free_mib=5120, used_mib=3072)
        left, cap = self.sample(hw, rows)
        self.assertIsNone(rows[0]["observed_mib"])
        self.assertEqual(cap["available_mib"], 0)
        self.assertEqual(cap["external_mib"], 2048)
        view = dashboard.projection({"gpu_required_mib": 1024}, left, cap)
        self.assertEqual(
            view["shortfall_mib"], 2048
        )  # 1024 MiB of headroom to recover, plus the model.

    def test_shared_host_reservations_and_gpu_heap_limit(self):
        hw = dict(
            backend="intel",
            unified_memory=True,
            total_mib=10 * 1024,
            free_mib=8 * 1024,
            host_total_bytes=32 * GIB,
            host_available_bytes=16 * GIB,
        )
        rows = [service("unified", 2048, GIB, pid=3)]
        left, cap = self.sample(hw, rows, ram={3: GIB})
        self.assertEqual(
            (cap["pool"], cap["budget_mib"], cap["available_mib"]),
            ("shared", 3072, 12 * 1024),
        )
        self.assertIsNone(rows[0]["observed_mib"])
        preview = dashboard.projection(
            {"gpu_required_mib": 3072, "host_required_bytes": GIB}, left, cap
        )
        self.assertEqual(
            (
                preview["required_mib"],
                preview["limiting_pool"],
                preview["shortfall_mib"],
            ),
            (4096, "gpu", 1024),
        )
        self.assertFalse(
            resources.fit(
                {"gpu_required_mib": 2}, dict(unified_memory=True, free_mib=9000)
            )["fits"]
        )

    def test_cpu_pool_uses_ram_headroom_and_real_anonymous_measurements(self):
        hw = dict(
            backend="cpu", host_available_bytes=10 * GIB, host_total_bytes=16 * GIB
        )
        rows = [service("cpu", 0, 3 * GIB, pid=10)]
        rows[0]["profile"]["cpu_only"] = True
        left, cap = self.sample(hw, rows, ram={10: GIB})
        self.assertEqual(cap["pool"], "host")
        self.assertEqual(cap["available_mib"], 6 * 1024)
        self.assertEqual(cap["used_mib"], 6 * 1024)
        self.assertEqual(rows[0]["observed_mib"], 1024)
        p = dict(cpu_only=True, gpu_required_mib=0, host_required_bytes=4 * GIB)
        self.assertEqual(dashboard.projection(p, left, cap)["remaining_mib"], 2048)

    def test_calibrated_template_never_combines_with_selected_adapter_or_other_engine(
        self,
    ):
        model = dict(id="model", harnesses=["llama"])
        prof = dict(
            id="base", model="model", gpu_required_mib=250, evidence="local-budget"
        )
        engines = [
            dict(id="llama", available=True, recipe=None),
            dict(id="ollama", available=True, recipe=None),
        ]
        with patch.object(recipes, "_options", return_value=(engines, None)):
            self.assertEqual(
                dashboard.select(model, {}, [prof], "auto", "base")[:2], ("llama", prof)
            )
            self.assertIsNone(dashboard.select(model, {}, [prof], "ollama", "base")[1])
        with patch.object(recipes, "_options", return_value=(engines, {"id": "addon"})):
            self.assertIsNone(dashboard.select(model, {}, [prof], "llama", "base")[1])

    def test_other_integrated_adapter_still_reserves_ram_in_current_pool(self):
        foreign = service("igpu", 4 * 1024, GIB, device="1")
        foreign["device"] = {"unified_memory": True}
        host = dict(
            backend="cpu", host_total_bytes=16 * GIB, host_available_bytes=8 * GIB
        )
        left, cap = self.sample(host, [foreign])
        self.assertEqual(cap["budget_mib"], 5 * 1024)
        self.assertEqual(cap["available_mib"], 1024)
        self.assertEqual(left["host_available_bytes"], 3 * GIB)

    def test_shortfall_recovers_outstanding_budget_and_system_reserve(self):
        hw = dict(backend="amd", total_mib=8192, free_mib=1024)
        left, cap = self.sample(hw, [service("existing", 4096)])
        result = dashboard.projection({"gpu_required_mib": 2048}, left, cap)
        self.assertEqual(result["shortfall_mib"], 9 * 1024)

    def test_unverified_model_cannot_reuse_calibrated_budget(self):
        model = dict(
            id="m",
            required=["m.gguf"],
            model="m.gguf",
            kind="text",
            harnesses=["llama"],
        )
        known = dict(
            model="m", id="calibrated", gpu_required_mib=100, evidence="local-budget"
        )
        with (
            patch.object(
                recipes, "assets", return_value={"m.gguf": dict(sha256="test")}
            ),
            patch.object(recipes, "selected_adapter", return_value=None),
            patch.object(recipes, "installed", return_value=True),
            patch.object(recipes, "verified", return_value=False),
            patch.object(recipes, "runtime_version", return_value="test"),
        ):
            self.assertEqual(
                dashboard.select(model, {}, [known], "llama")[:2], (None, None)
            )


class WorkspaceTests(unittest.TestCase):
    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        state = Path(self.stack.enter_context(TemporaryDirectory()))
        self.stack.enter_context(patch.object(library, "STATE", state))
        self.stack.enter_context(patch.object(instances, "STATE", state))
        self.rows = [service("first", 100), service("second", 200)]
        self.live = self.stack.enter_context(
            patch.object(instances, "instances", return_value=self.rows)
        )
        self.device = self.stack.enter_context(
            patch.object(resources, "hardware", return_value={})
        )
        self.stack.enter_context(patch.object(resources, "gpu_id", return_value="0"))
        self.stack.enter_context(patch.object(library, "registry", return_value=[]))
        self.stack.enter_context(
            patch.object(
                library, "model_by_id", return_value=dict(id="model", name="example")
            )
        )
        self.stack.enter_context(
            patch.object(
                dashboard, "select", return_value=("llama", self.rows[0]["profile"], "")
            )
        )
        self.check = self.stack.enter_context(
            patch.object(instances, "admission", return_value={"fits": True})
        )
        self.start = self.stack.enter_context(patch.object(instances, "start_locked"))
        self.stop = self.stack.enter_context(patch.object(instances, "stop_locked"))

    def command(self, action, name="Two models"):
        return dashboard.workspace_command(Namespace(operation=action, name=name))

    def test_save_restore_retry_and_delete(self):
        self.command("save")
        self.command("save")
        rows = self.command("list")["workspaces"]
        self.assertEqual(len(rows), 1)
        self.assertEqual([e["id"] for e in rows[0]["instances"]], ["first", "second"])
        self.assertEqual(self.command("restore")["started"], [])
        self.live.return_value = self.rows[:1]
        self.assertEqual(self.command("restore")["started"], ["second"])
        self.assertEqual(self.start.call_count, 1)
        self.command("delete")
        self.assertEqual(self.command("list")["workspaces"], [])

    def test_workspace_order_survives_updates(self):
        for name in ("Audio", "Chat", "Vision"):
            self.command("save", name)
        self.command("move-up", "Vision")
        self.command("save", "Vision")
        self.command("move-up", "Audio")
        self.assertEqual([w["name"] for w in self.command("list")["workspaces"]], ["Audio", "Vision", "Chat"])
        self.command("move-down", "Audio")
        self.command("delete", "Chat")
        self.assertEqual([w["name"] for w in self.command("list")["workspaces"]], ["Vision", "Audio"])
        with self.assertRaisesRegex(ValueError, "Workspace not found"):
            self.command("move-down", "Missing")

    def test_preflight_and_rollback_leave_preexisting_instances_untouched(self):
        self.command("save")
        self.live.return_value = []
        self.check.side_effect = [
            {"fits": True},
            {"fits": False, "reason": "Not enough RAM"},
        ]
        with self.assertRaisesRegex(ValueError, "Not enough RAM"):
            self.command("restore")
        self.start.assert_not_called()
        self.check.side_effect = None
        self.live.return_value = [service("unrelated", 50)]
        self.start.side_effect = [{}, ValueError("second failed")]
        with self.assertRaisesRegex(ValueError, "second failed"):
            self.command("restore")
        self.assertEqual(
            [x.args[0] for x in self.stop.call_args_list], ["second", "first"]
        )

    def test_saved_devices_are_selected_for_each_launch_and_hardware_changes_abort(
        self,
    ):
        self.rows[1]["gpu"] = "1"
        self.device.side_effect = lambda: {
            "device_name": "adapter " + os.environ.get("AI_VAULT_GPU", "0")
        }
        with patch.dict(os.environ, AI_VAULT_GPU="4"):
            self.command("save")
            self.live.return_value = []
            seen = []
            self.start.side_effect = lambda *args: seen.append(
                os.environ["AI_VAULT_GPU"]
            )
            self.command("restore")
            self.assertEqual(seen, ["0", "1"])
            self.assertEqual(os.environ["AI_VAULT_GPU"], "4")
            self.device.side_effect = lambda: {"device_name": "replacement GPU"}
            self.start.reset_mock()
            with self.assertRaisesRegex(ValueError, "hardware .* changed"):
                self.command("restore")
            self.start.assert_not_called()
            self.assertEqual(os.environ["AI_VAULT_GPU"], "4")

    def test_name_collision_preserves_running_instance(self):
        self.command("save")
        self.live.return_value = [dict(self.rows[0], model="unrelated")]
        with self.assertRaisesRegex(ValueError, "already in use"):
            self.command("restore")
        self.start.assert_not_called()
        self.stop.assert_not_called()
