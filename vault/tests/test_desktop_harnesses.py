import argparse
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import desktop_advisor
import harness_catalog
import optimization_jobs


class HarnessInstallationTest(unittest.TestCase):
    def test_package_index_does_exact_matching_and_handles_missing_tools(self):
        result = subprocess.CompletedProcess([], 0, stdout="ollama-extra\nollama\nvllm-extra\n")
        with patch("harness_catalog.shutil.which", return_value="found"), patch("harness_catalog.subprocess.run", return_value=result) as query:
            self.assertEqual(harness_catalog.available_packages(), {"ollama"})
        self.assertEqual(query.call_args.args[0], ["pacman", "-Slq"])
        with patch("harness_catalog.shutil.which", return_value=None), patch("harness_catalog.subprocess.run") as query:
            self.assertEqual(harness_catalog.available_packages(), set())
            query.assert_not_called()

    def test_install_uses_allowlisted_package_and_falls_back_to_publisher(self):
        with patch("harness_catalog.available_packages", return_value={"ollama"}), patch("harness_catalog.subprocess.Popen") as launch:
            harness_catalog.install("ollama")
            self.assertEqual(launch.call_args.args[0], ["xdg-terminal-exec", "--title=Install ollama", "--", "sudo", "pacman", "-S", "--needed", "--", "ollama"])
            with self.assertRaises(ValueError):
                harness_catalog.install("unknown")
            self.assertEqual(launch.call_count, 1)
        with patch("harness_catalog.available_packages", return_value=set()), patch("harness_catalog.webbrowser.open", return_value=True) as browser:
            harness_catalog.install("ollama")
            browser.assert_called_once_with("https://ollama.com/download/linux")


class DesktopAdvisorTest(unittest.TestCase):
    def test_discovery_uses_selected_profile_and_honors_custom_providers(self):
        with tempfile.TemporaryDirectory() as folder, patch.dict(os.environ, {"CODEX_HOME":folder}):
            config = Path(folder) / "config.toml"
            config.write_text('profile = "work"\nmodel = "main"\n[profiles.work]\nmodel = "chosen"\n')
            result = subprocess.CompletedProcess([], 0, stdout="codex\n")
            with patch("desktop_advisor.shutil.which", side_effect=lambda name: "/bin/" + name), patch("desktop_advisor.subprocess.run", return_value=result):
                self.assertEqual(desktop_advisor.discover()["model"], "chosen")
                config.write_text('model_provider = "private"\n')
                self.assertFalse(desktop_advisor.discover()["available"])
        with patch("desktop_advisor.shutil.which", return_value=None):
            self.assertFalse(desktop_advisor.discover()["available"])

    def test_advisor_consent_and_single_text_request(self):
        desktop = {"agent":"codex", "model":"local-selection", "name":"Codex", "available":True}
        def answer(command, **options):
            self.assertIn("--ignore-user-config", command)
            self.assertIn("--ignore-rules", command)
            self.assertIn("read-only", command)
            self.assertEqual(command[command.index("--model") + 1], "local-selection")
            self.assertEqual(options["input"], "Test 8192 tokens")
            self.assertEqual(Path(options["cwd"]), Path(command[command.index("-o") + 1]).parent)
            Path(command[command.index("-o") + 1]).write_text("Recorded reply.")
            return subprocess.CompletedProcess(command, 0)
        with tempfile.TemporaryDirectory() as folder, patch.object(optimization_jobs.library, "STATE", Path(folder)), patch.object(desktop_advisor, "discover", return_value=desktop):
            base = dict(off=False, model=None, endpoint=None)
            self.assertEqual(optimization_jobs.advisor_config(), {})
            configured = optimization_jobs.advisor_config(argparse.Namespace(omarchy=True, **base))
            self.assertEqual(configured["source"], "omarchy")
            with patch("desktop_advisor.subprocess.run", side_effect=answer):
                self.assertEqual(desktop_advisor.complete("Test 8192 tokens", desktop), "Recorded reply.")
            optimization_jobs.advisor_config(argparse.Namespace(omarchy=False, off=True, model=None, endpoint=None))
            self.assertEqual(optimization_jobs.advisor_config(), {})

    def test_failed_agent_and_unsupported_agent_surface_actionable_errors(self):
        with patch("desktop_advisor.subprocess.run", return_value=subprocess.CompletedProcess([], 1)) as invoke:
            with self.assertRaisesRegex(ValueError, "sign-in"):
                desktop_advisor.complete("trial", {"agent":"claude", "available":True})
            command = invoke.call_args.args[0]
            self.assertIn("--safe-mode", command)
            self.assertEqual(command[command.index("--tools") + 1], "")
            with self.assertRaises(ValueError):
                desktop_advisor.complete("trial", {"agent":"external", "available":False, "reason":"Not supported"})
            self.assertEqual(invoke.call_count, 1)
