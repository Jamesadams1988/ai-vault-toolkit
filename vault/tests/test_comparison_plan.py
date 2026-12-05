"""A/B selection, capacity estimates and verified concurrency."""
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import recipe_forecast
import recipe_trials
import recipes
import test_recipes


class ComparisonTests(unittest.TestCase):
    def setUp(self):
        # Reuse the controller's isolated model/engine fixture.
        case = test_recipes.RecipeTests()
        case.setUp()
        self.addCleanup(case.doCleanups)
        self.fixture = case

    def test_frozen_selection_limits_real_candidates_and_keeps_previous_trials(self):
        plan = recipes.plan("m", "llama", 128, 2)
        first, other = [p["id"] for p in plan["candidates"] if p["sessions"] == 2]
        self.assertEqual({p["sessions"] for p in plan["candidates"]}, {1,2})
        self.assertTrue(plan["concurrent"])
        def measured(model, profile, device, active, timeout):
            self.assertEqual(profile["sessions"], 2)
            return dict(evidence="concurrent-short-prompt", elapsed_seconds=.75,
                        gpu_required_mib=0, host_required_bytes=4096, tokens_per_second=10, sessions_verified=2)
        with patch.object(recipes, "trial", side_effect=measured) as trial:
            outcome = recipes.optimize("m","llama",128,30,2,[first])
            self.assertEqual([o["profile"]["id"] for o in outcome["trials"]], [first])
            self.assertEqual(trial.call_count, 1)
            recipes.optimize("m","llama",128,30,2,[other])
            self.assertEqual(trial.call_count, 2)
            with self.assertRaisesRegex(ValueError, "changed"):
                recipes.optimize("m","llama",128,30,1,[first])
            self.assertEqual(trial.call_count, 2)
        tested = recipes.options("m")["engines"][0]["recipe"]["tested"]
        self.assertEqual({t["profile"]["id"] for t in tested}, {first, other})

    def test_native_slots_are_configured_and_context_is_per_session(self):
        import engines
        choice = list(recipes.candidates(self.fixture.model, dict(id="llama", signature="s", asset_signature="f"),
                                         None, self.fixture.hw, 128, 4))[0]
        with patch.object(engines,"installed",return_value=True), patch.object(engines,"llama_server",return_value="server"):
            command = engines.command(self.fixture.model,"llama",choice,8088)
        self.assertEqual(command[command.index("--ctx-size")+1], "512")
        self.assertEqual(command[command.index("--parallel")+1], "4")
        with patch.object(recipe_trials, "request", return_value=[dict(id=0,n_ctx=32)]):
            with self.assertRaisesRegex(ValueError, "allocate"):
                recipe_trials.parallel_generation(8088, choice, 1e12)

    def test_concurrent_trials_require_supported_engine(self):
        plan = recipes.plan("m","ollama",128,2)
        self.assertFalse(plan["candidates"])
        self.assertTrue(any("llama.cpp" in reason for reason in plan["issues"]))


class ForecastTests(unittest.TestCase):
    def test_same_layout_calibrates_estimate_and_preserves_nonlaunchable_status(self):
        model = dict(kind="text",harnesses=["llama"])
        def entry(ctx, mem, n, cache):
            return dict(engine="llama", profile=dict(context=ctx,sessions=n,gpu_required_mib=mem,
                        host_required_bytes=2000,cache=cache), preview=dict(state="conflict",limiting_pool="gpu"))
        data = [entry(2048,3000,1,"q8"),entry(4096,4000,1,"q8"),
                entry(2048,4100,2,"q8"),entry(4096,4700,2,"q4")]
        proposals = recipe_forecast.suggestions(model, data, 2700, 5000)
        self.assertEqual(proposals[0]["estimate_mib"], 2500)
        self.assertEqual(proposals[0]["sessions"], 1)
        self.assertIsNone(proposals[1]["estimate_mib"])
        self.assertTrue(all("fits" not in p for p in proposals))

    def test_declines_to_extrapolate_over_host_conflict(self):
        choice = dict(engine="llama",profile=dict(context=4096,sessions=1,gpu_required_mib=30),
                      preview=dict(limiting_pool="host"))
        rows = recipe_forecast.suggestions(dict(kind="text",harnesses=["llama"]), [choice], 100, 2)
        self.assertTrue(all(p["estimate_mib"] is None for p in rows))
