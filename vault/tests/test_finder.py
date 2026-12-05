import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import finder
import resources

GIB = 1024**3


class FinderTests(unittest.TestCase):
    def budget(self, backend="nvidia", ram=24, gpu=8, disk=64, unified=False):
        return dict(
            backend=backend,
            host_available_bytes=ram * GIB,
            free_mib=gpu * 1024,
            total_mib=gpu * 1024,
            disk_free_bytes=disk * GIB,
            unified_memory=unified,
        )

    def test_gpu_default_and_larger_opt_in(self):
        small = finder.estimate(2 * GIB, self.budget(), larger=False)
        self.assertTrue(small["fits"])
        self.assertEqual(small["placement"], "gpu")
        self.assertFalse(finder.estimate(10 * GIB, self.budget(), larger=False)["fits"])
        self.assertEqual(
            finder.estimate(10 * GIB, self.budget(), larger=True)["placement"], "ram"
        )

    def test_storage_and_ram_are_separate_requirements(self):
        self.assertFalse(
            finder.estimate(16 * GIB, self.budget(disk=10), larger=True)["fits"]
        )
        self.assertFalse(
            finder.estimate(48 * GIB, self.budget(ram=8, gpu=4), larger=True)["fits"]
        )
        self.assertFalse(finder.estimate(0, self.budget(), larger=True)["fits"])
        self.assertTrue(
            finder.estimate(2 * GIB, self.budget(disk=0), missing=0)["fits"]
        )

    def test_larger_split_can_use_distinct_device_and_host_pools(self):
        hw = self.budget(ram=20, gpu=16, disk=50)
        self.assertFalse(finder.estimate(20 * GIB, hw)["fits"])
        self.assertEqual(
            finder.estimate(20 * GIB, hw, larger=True)["placement"], "hybrid"
        )
        hw["unified_memory"] = True
        self.assertFalse(finder.estimate(20 * GIB, hw, larger=True)["fits"])

    def test_cpu_shared_and_unknown_gpu(self):
        self.assertTrue(finder.estimate(2 * GIB, self.budget("cpu", gpu=0))["fits"])
        self.assertFalse(
            finder.estimate(
                12 * GIB, self.budget("amd", ram=8, gpu=8, unified=True), larger=True
            )["fits"]
        )
        hw = self.budget("intel")
        hw["free_mib"] = None
        self.assertEqual(finder.estimate(2 * GIB, hw)["placement"], "ram")

    def test_media_needs_compatible_resources(self):
        self.assertFalse(
            finder.estimate(GIB, self.budget("cpu", gpu=0), kind="video")["fits"]
        )
        profile = {"gpu_required_mib": 2048, "host_required_bytes": 4 * GIB}
        self.assertTrue(
            finder.estimate(GIB, self.budget(), kind="image", references=[profile])[
                "fits"
            ]
        )
        self.assertFalse(
            finder.estimate(
                GIB, self.budget(ram=3), kind="image", references=[profile]
            )["fits"]
        )

    def test_missing_archived_host_budget_uses_weight_estimate(self):
        r = finder.estimate(
            3 * GIB,
            self.budget(),
            kind="image",
            references=[{"gpu_required_mib": 2048}],
        )
        self.assertTrue(r["fits"])
        self.assertIn("estimated", r["reason"])
        self.assertFalse(
            finder.estimate(
                8 * GIB,
                self.budget(ram=4),
                kind="image",
                references=[{"gpu_required_mib": 2048}],
            )["fits"]
        )

    def test_unknown_sizes_fail_closed(self):
        for n in (None, 0, -1, True):
            self.assertFalse(finder.estimate(n, self.budget())["fits"])
        self.assertFalse(finder.estimate(GIB, {"backend": "cpu"})["fits"])

    def test_download_into_memory_backed_storage_spends_ram_once(self):
        hw = self.budget("cpu", ram=10, gpu=0, disk=50)
        hw["disk_memory_backed"] = True
        self.assertFalse(finder.estimate(5 * GIB, hw)["fits"])
        self.assertTrue(finder.estimate(5 * GIB, hw, missing=0)["fits"])

    def test_gpu_probe_falls_back_without_vendor_utility(self):
        import os
        from unittest.mock import patch

        with (
            patch.dict(os.environ, {"AI_VAULT_BACKEND": "auto"}),
            patch.object(resources, "smi", side_effect=FileNotFoundError),
            patch(
                "vulkan_memory.gpu",
                return_value=dict(
                    backend="intel", unified_memory=True, available=True, free_mib=5000
                ),
            ),
        ):
            info = resources.hardware()
            self.assertEqual(info["backend"], "intel")
            self.assertTrue(info["unified_memory"])
        with (
            patch.dict(os.environ, {"AI_VAULT_BACKEND": "cpu"}),
            patch.object(resources, "smi", side_effect=AssertionError),
        ):
            self.assertEqual(resources.hardware()["backend"], "cpu")

    def test_session_memory_limits_include_ancestors(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            group = root / "parent" / "child"
            group.mkdir(parents=True)
            (root / "parent/memory.max").write_text(str(6 * GIB))
            (root / "parent/memory.current").write_text(str(4 * GIB))
            (group / "memory.max").write_text("max")
            (group / "memory.current").write_text("0")
            self.assertEqual(
                resources.cgroup_limits(root, "/parent/child"), (6 * GIB, 2 * GIB)
            )


if __name__ == "__main__":
    unittest.main()
