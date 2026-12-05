import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import clients


class ClientTests(unittest.TestCase):
    def test_prior_vault_client_can_be_found_without_editing_the_shell_path(self):
        with (
            TemporaryDirectory() as tmp,
            patch.dict(
                clients.os.environ, {"XDG_DATA_HOME": tmp, "PATH": ""}, clear=True
            ),
        ):
            pkg = Path(tmp) / "ai-vault/runtime/agents/pi-install/node_modules/.bin/pi"
            pkg.parent.mkdir(parents=True)
            pkg.write_text("#!/bin/sh\nexit 0\n")
            pkg.chmod(0o700)
            self.assertEqual(clients.executable("pi"), str(pkg))
            with patch.dict(clients.os.environ, {"AI_VAULT_PI": "/missing-client"}):
                self.assertIsNone(clients.executable("pi"))

    def test_set_up_and_refresh_local_model_endpoint(self):
        with (
            TemporaryDirectory() as temp,
            patch.object(clients.library, "ROOT", Path("/model data")),
            patch.object(clients.library, "STATE", Path(temp)),
        ):
            opts = {
                "engines": [
                    {
                        "id": "llama",
                        "available": True,
                        "optimized": True,
                        "recipe": {"context": 2048},
                    }
                ]
            }
            result = clients.configure("a-small-model", "llama", "terminal", opts)
            self.assertTrue(Path(result["path"]).is_file())
            self.assertIn("a-small-model", Path(result["path"]).read_text())
            self.assertIn(
                "llama",
                clients.list_clients("a-small-model", opts)[0]["configured_engines"],
            )
            opts["engines"][0]["optimized"] = False
            with self.assertRaises(ValueError):
                clients.configure("a-small-model", "llama", "terminal", opts)

    def test_loopback_proxy_exemptions_keep_existing_rules(self):
        with patch.dict(
            clients.os.environ, {"NO_PROXY": "one.example", "no_proxy": "two.example"}
        ):
            result = clients.local_environment({})
        self.assertEqual(result["NO_PROXY"], result["no_proxy"])
        self.assertTrue(
            {"127.0.0.1", "localhost", "::1", "one.example", "two.example"}
            <= set(result["no_proxy"].split(","))
        )

    def test_client_configs_are_scoped_to_served_alias(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            argv, env = clients.arguments(
                "pi", "pi", root, "http://127.0.0.1:4100/v1", "serving:alias", 2048
            )
            self.assertIn("serving:alias", argv)
            self.assertEqual(env["PI_CODING_AGENT_DIR"], str(root))
            import json

            p = json.loads((root / "models.json").read_text())["providers"]["vault"]
            self.assertEqual(p["baseUrl"], "http://127.0.0.1:4100/v1")
            self.assertEqual(p["models"][0]["contextWindow"], 2048)
