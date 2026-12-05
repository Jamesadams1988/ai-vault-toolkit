"""Progress, retained measurements and consent for the optional local advisor."""
import argparse
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import optimization_jobs as jobs


class OptimizationProgressTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        state = patch.object(jobs.library, "STATE", Path(folder.name))
        state.start()
        self.addCleanup(state.stop)
        self.args = argparse.Namespace(action="track-optimize", model="example", engine="llama",
                                       context=128, timeout=10, run_id="test-benchmark")
        self.latest = argparse.Namespace(action="optimization-status", id="latest")

    def test_retains_measured_progress_and_actual_advisor_reply(self):
        jobs.advisor_config(argparse.Namespace(off=False, endpoint="http://localhost:8000/v1", model="local"))
        def benchmark(*_):
            jobs.progress("Measured", "Completed the trial.", measurement={"tokens_per_second": 12})
            return {"recipes": [], "trials": [{"engine":"llama","profile":{"context":128},
                    "measurement":{"tokens_per_second":12},"status":"passed"}]}
        answer = {"choices":[{"message":{"content":"Measured 12 tokens per second."}}]}
        with patch("recipes.optimize", side_effect=benchmark), patch("recipe_trials.request", return_value=answer) as ask:
            jobs.track(self.args)
        result = jobs.run(self.latest)
        self.assertEqual(result["status"], "complete")
        self.assertEqual([e["stage"] for e in result["events"]], ["Preflight","Measured","Advisor","Finished"])
        self.assertEqual(result["conversation"][0]["text"], ask.call_args.args[2]["messages"][0]["content"])
        self.assertEqual(result["conversation"][1]["text"], answer["choices"][0]["message"]["content"])
        with self.assertRaises(FileExistsError):
            jobs.track(self.args)

    def test_reports_failures_without_an_advisor(self):
        self.assertEqual(jobs.run(self.latest), {})
        with patch("recipes.optimize", side_effect=ValueError("No engine")), patch("recipe_trials.request") as ask:
            with self.assertRaisesRegex(ValueError, "No engine"):
                jobs.track(self.args)
        ask.assert_not_called()
        result = jobs.run(self.latest)
        self.assertEqual(result["status"], "failed")
        self.assertEqual(result["events"][-1]["message"], "No engine")
        self.assertEqual(result["conversation"], [])

    def test_rejects_remote_endpoints_and_invalid_run_paths(self):
        for endpoint in ("http://example.org/v1", "http://key@localhost:3000/v1", "http://localhost/v1?key=1"):
            with self.assertRaises(ValueError):
                jobs.endpoint_port(endpoint)
        with self.assertRaises(ValueError):
            jobs.run_path("../outside")
