import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import profiles


class ProfileTests(unittest.TestCase):
    def test_per_session_context_is_not_divided_again(self):
        p = {"context": 8192, "sessions": 32, "gpu_layers": 99, "cache": "q8_0"}
        c = profiles.llama_command("/bin/llama", "/model.gguf", "m", p, 8088)
        self.assertEqual(c[c.index("--ctx-size") + 1], "262144")
        self.assertEqual(c[c.index("--kv-unified-per-slot") + 1], "8192")
        self.assertEqual(c[c.index("--parallel") + 1], "32")

    def test_invalid_native_context_rejected(self):
        with self.assertRaises(ValueError):
            profiles.validate(
                {"context": 524288, "sessions": 1, "cache": "q8_0", "gpu_layers": 99}
            )

    def test_unknown_cache_rejected(self):
        with self.assertRaises(ValueError):
            profiles.validate(
                {"context": 8192, "sessions": 1, "cache": "bad", "gpu_layers": 99}
            )

    def test_capacity_experiments_can_exceed_sixty_four_sessions(self):
        command = profiles.llama_command(
            "/bin/llama",
            "/model.gguf",
            "m",
            {"context": 8192, "sessions": 80, "gpu_layers": 99, "cache": "q5_0"},
            8088,
        )
        self.assertEqual(command[command.index("--parallel") + 1], "80")
        self.assertEqual(command[command.index("--ctx-size") + 1], str(80 * 8192))

    def test_zero_sessions_rejected(self):
        with self.assertRaises(ValueError):
            profiles.validate(
                {"context": 8192, "sessions": 0, "cache": "q8_0", "gpu_layers": 99}
            )

    def test_moe_offload_explicit(self):
        p = {
            "context": 32768,
            "sessions": 2,
            "gpu_layers": 99,
            "cache": "q4_0",
            "cpu_moe_layers": 20,
        }
        c = profiles.llama_command("/bin/llama", "/model.gguf", "m", p, 8088)
        self.assertEqual(c[c.index("--n-cpu-moe") + 1], "20")

    def test_allocation_is_not_full_context_validation(self):
        self.assertEqual(
            profiles.evidence(
                {"status": "passed", "startup": True, "short": {"passed": True}}
            ),
            "short-prompt",
        )
        self.assertEqual(
            profiles.evidence({"status": "passed", "long": {"passed": True}}),
            "full-context",
        )

    def test_no_mmap_uses_current_engine_load_mode(self):
        c = profiles.llama_command(
            "/bin/llama",
            "/model.gguf",
            "m",
            {
                "context": 8192,
                "sessions": 1,
                "cache": "q8_0",
                "gpu_layers": 99,
                "no_mmap": True,
            },
            8088,
        )
        self.assertIn("--load-mode", c)
        self.assertNotIn("--no-mmap", c)

    def test_extended_context_requires_explicit_supported_yarn_settings(self):
        p = {
            "context": 1010000,
            "sessions": 1,
            "cache": "q4_0",
            "gpu_layers": 99,
            "rope_scaling": "yarn",
            "rope_scale": 4,
            "yarn_orig_ctx": 262144,
            "rope_freq_base": 10000000,
        }
        c = profiles.llama_command("/bin/llama", "/model.gguf", "m", p, 8088)
        self.assertEqual(c[c.index("--rope-scale") + 1], "4")
        self.assertEqual(c[c.index("--yarn-orig-ctx") + 1], "262144")
        self.assertEqual(c[c.index("--rope-scaling") + 1], "yarn")
        bad = dict(p, rope_scale=0.25)
        with self.assertRaises(ValueError):
            profiles.validate(bad)

    def test_dense_ffn_offload_preserves_attention_on_gpu(self):
        c = profiles.llama_command(
            "/bin/llama",
            "/model.gguf",
            "m",
            {
                "context": 262144,
                "sessions": 1,
                "cache": "q4_0",
                "gpu_layers": 99,
                "cpu_ffn_layers": 24,
                "no_op_offload": True,
            },
            8088,
        )
        self.assertEqual(c[c.index("--n-gpu-layers") + 1], "99")
        self.assertEqual(c[c.index("--n-cpu-ffn") + 1], "24")
        self.assertIn("--no-op-offload", c)

    def test_host_kv_cache_is_an_explicit_supported_option(self):
        p = {
            "context": 1000000,
            "sessions": 1,
            "cache": "q4_0",
            "gpu_layers": 99,
            "no_kv_offload": True,
            "rope_scaling": "yarn",
            "rope_scale": 4,
            "yarn_orig_ctx": 262144,
            "rope_freq_base": 10000000,
        }
        command = profiles.llama_command("/bin/llama", "/model.gguf", "m", p, 8088)
        self.assertIn("--no-kv-offload", command)
        self.assertIn("host RAM", profiles.cache_description(p))
        with self.assertRaises(ValueError):
            profiles.validate(dict(p, no_kv_offload="yes"))

    def test_key_and_value_cache_precision_can_differ(self):
        p = {
            "context": 8192,
            "sessions": 64,
            "cache": "q8_0",
            "cache_k": "q8_0",
            "cache_v": "q4_0",
        }
        c = profiles.llama_command("/bin/llama", "/model.gguf", "m", p, 8088)
        self.assertEqual(c[c.index("--cache-type-k") + 1], "q8_0")
        self.assertEqual(c[c.index("--cache-type-v") + 1], "q4_0")
        with self.assertRaises(ValueError):
            profiles.validate(dict(p, cache_v="invalid"))

    def test_capacity_records_completed_requests_without_hiding_retrieval_errors(self):
        request = {
            "prompt_tokens": 7936,
            "timings": {"prompt_n": 7936, "predicted_n": 128},
            "truncated": False,
            "passed": True,
        }
        result = {
            "status": "failed",
            "profile": {"context": 8192, "sessions": 2},
            "long": {
                "passed": False,
                "requests": [request, dict(request, passed=False)],
            },
            "slots": [{"n_ctx": 8192}, {"n_ctx": 8192}],
            "resources": {"peak_active_slots": 2, "guard_error": None},
        }
        capacity = profiles.capacity_result(result)
        self.assertTrue(capacity["passed"])
        self.assertEqual(capacity["retrieval_correct"], 1)
        self.assertEqual(
            profiles.evidence(dict(result, capacity=capacity)), "capacity-tested"
        )
        result["long"]["requests"][1]["truncated"] = True
        self.assertFalse(profiles.capacity_result(result)["passed"])


if __name__ == "__main__":
    unittest.main()
