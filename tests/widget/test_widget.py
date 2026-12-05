"""Run with python tests/widget/test_widget.py on Omarchy with Sway and wtype."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest

HERE = Path(__file__).resolve().parent
SHELL = Path(os.environ.get("OMARCHY_PATH", "/usr/share/omarchy")) / "shell"
REQUIRED = ("qs", "sway", "wtype")


@unittest.skipUnless(all(shutil.which(c) for c in REQUIRED) and (SHELL / "Ui").is_dir(),
                     "Needs Omarchy, Quickshell, Sway and wtype")
class WidgetTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        folder = Path(temp.name)
        self.env = os.environ.copy()
        for name in ("DISPLAY", "WAYLAND_DISPLAY", "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE",
                     "DBUS_SESSION_BUS_ADDRESS"):
            self.env.pop(name, None)
        self.env.update(HOME=temp.name, XDG_RUNTIME_DIR=temp.name,
                        WLR_BACKENDS="headless", WLR_HEADLESS_OUTPUTS="1",
                        WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1",
                        QT_QUICK_BACKEND="software", QT_QPA_PLATFORM="wayland",
                        LANG="C.UTF-8", AI_VAULT_COMMAND=str(HERE / "controller.py"))
        for name in ("CONFIG", "DATA", "STATE", "CACHE"):
            self.env["XDG_" + name + "_HOME"] = str(folder / name.lower())
        self.shell = folder / "shell"
        self.shell.mkdir()
        for name in ("Ui", "Commons"):
            (self.shell / name).symlink_to(SHELL / name)
        (self.shell / "vault").symlink_to(HERE.parents[1] / "plugin")
        shutil.copy(HERE / "shell.qml", self.shell)
        config = folder / "sway.conf"
        config.write_text("output HEADLESS-1 mode 1080x900\nxwayland disable\n")
        log = (folder / "desktop.log").open("w+")
        self.addCleanup(log.close)
        self.log = log
        self.launch(["sway", "-c", config])
        socket = self.wait(lambda: next((p for p in folder.glob("wayland-*") if p.is_socket()), None))
        self.env["WAYLAND_DISPLAY"] = socket.name
        self.launch(["qs", "-p", self.shell])

    def launch(self, args):
        proc = subprocess.Popen(args, env=self.env, stdout=self.log, stderr=self.log)
        def stop():
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        self.addCleanup(stop)

    def wait(self, predicate):
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            try:
                result = predicate()
                if result:
                    return result
            except (subprocess.CalledProcessError, json.JSONDecodeError, KeyError, IndexError):
                pass
            time.sleep(.05)
        self.log.flush()
        self.log.seek(0)
        self.fail("Timed out waiting for the widget.\n" + self.log.read()[-1600:])

    def ipc(self, *args):
        output = subprocess.check_output(["qs", "-p", self.shell, "ipc", "call", "test", *args],
                                         env=self.env, stderr=subprocess.DEVNULL, text=True, timeout=3)
        return json.loads(output)

    def until(self, predicate):
        self.wait(lambda: predicate(self.ipc("state")))

    def click(self, label):
        self.wait(lambda: self.ipc("click", label))

    def type_query(self, text):
        # A virtual keyboard needs one compositor round trip before sending keys.
        subprocess.run(["wtype", "-s", "300", "-M", "ctrl", "-k", "a", "-m", "ctrl",
                        "-k", "BackSpace", "-s", "30", text, "-s", "30"], env=self.env, check=True)

    def test_engine_setup_help(self):
        state = Path(self.env["XDG_RUNTIME_DIR"]) / "model-state.json"
        state.write_text(json.dumps({"missing_engine": True}))
        self.click("Find")
        self.click("Vault catalog")
        self.until(lambda s: s["results"] == ["sample"])
        self.click("Inspect")
        self.click("Use model")
        self.until(lambda s: not s["options"]["engines"][0]["available"])
        self.assertTrue(self.ipc("click", "Engine setup help"))
        self.until(lambda s: s["message"] == "docs completed")

    def test_live_settings_compact_and_workspaces(self):
        state = Path(self.env["XDG_RUNTIME_DIR"]) / "model-state.json"
        state.write_text(json.dumps({"optimized": True, "running": True}))
        self.until(lambda s: s["page"] == "capacity" and s["instances"] == 1)
        self.click("Workspace name")
        self.type_query("Voice desk")
        self.click("Save workspace")
        self.until(lambda s: any(w["name"] == "Voice desk" for w in s["workspaces"]))
        self.click("Unload")
        self.until(lambda s: s["instances"] == 0)
        self.click("Restore")
        self.until(lambda s: s["instances"] == 1)
        self.click("Remove")
        self.click("Confirm removal")
        self.until(lambda s: not s["workspaces"])
        self.click("Live")
        self.until(lambda s: s["samples"] >= 2 and any("loaded" in e["message"] for e in s["events"]))
        self.click("Pause charts")
        self.click("15 min")
        before, rewound = self.ipc("rewind")
        self.assertLess(rewound, before)
        self.click("Resume live")
        self.click("Inspect")
        self.click("Settings")
        self.click("Harnesses")
        self.until(lambda s: any(h["id"] == "llama" for h in s["harnesses"]))
        self.click("llama.cpp")
        self.click("Default LLM")
        self.click("Local API address")
        self.type_query("http://127.0.0.1:8088/v1")
        self.click("Model ID")
        self.type_query("sample")
        self.click("Save default LLM")
        self.until(lambda s: s["advisor"].get("model") == "sample")
        self.click("Turn off")
        self.until(lambda s: not s["advisor"])
        self.click("Appearance")
        self.click("Stacked bar")
        self.click("Light")
        self.until(lambda s: s["appearance"]["display"] == "bar" and s["appearance"]["theme"] == "light")
        pref_file = Path(self.env["XDG_CONFIG_HOME"]) / "ai-vault-appearance.ini"
        self.wait(lambda: pref_file.is_file() and "light" in pref_file.read_text() and "bar" in pref_file.read_text())
        self.click("System")
        self.until(lambda s: s["appearance"]["theme"] == "system")
        self.click("Shown")
        self.until(lambda s: len(s["appearance"]["widgets"]) == 3)
        self.click("Reset appearance")
        self.until(lambda s: s["appearance"]["display"] == "pillar" and len(s["appearance"]["widgets"]) == 4)
        self.click("Compact")
        self.until(lambda s: s["compact"])
        self.click("Inspect")
        self.until(lambda s: s["page"] == "live" and not s["compact"])

    def test_return_from_model_detail(self):
        self.click("My models")
        self.click("Use model")
        self.click("←  Back to My models")
        self.click("View launch recipes")
        self.until(lambda s: s["page"] == "capacity" and s["previewId"] == "sample")
        self.click("Model details")
        self.click("←  Back to Capacity")
        self.until(lambda s: s["page"] == "capacity" and s["previewId"] == "sample")

    def test_enable_local_gguf(self):
        state = Path(self.env["XDG_RUNTIME_DIR"]) / "model-state.json"
        state.write_text(json.dumps({"external": True}))
        self.click("My models")
        self.click("Use model")
        self.click("Enable in Vault")
        self.until(lambda s: any(e["available"] for e in s["options"].get("engines", [])))
        self.click("Auto optimize")
        self.until(lambda s: s["optimization"].get("stage") == "Finished")

    def test_fit_conflict_and_unknown(self):
        state = Path(self.env["XDG_RUNTIME_DIR"]) / "model-state.json"
        for fit in ("conflict", "unknown"):
            state.write_text(json.dumps({"optimized": True, "fit": fit}))
            self.click("My models")
            self.click("Use model")
            self.click("Start model")
            self.until(lambda s: s["preview"].get("state") == fit)
            self.assertFalse(self.ipc("click", "Launch instance"))
            if fit == "conflict":
                self.assertEqual(self.ipc("state")["preview"]["shortfall_mib"], 4096)
                self.click("Review capacity conflict")
                self.click("Find a smaller model")
                self.until(lambda s: s["page"] == "find")
            else:
                self.click("Configure or optimize")
                self.until(lambda s: s["page"] == "library")

    def test_hub_filters(self):
        self.click("Find")
        self.click("Most downloaded  ▾")
        self.click("Trending")
        self.until(lambda s: s["results"] == ["remote"])
        self.click("Search more repositories")
        self.click("Filters")
        self.click("All libraries  ▾")
        self.click("GGUF")
        self.click("Inspect")
        self.click("LoRA adapters")
        self.until(lambda s: s["page"] == "addons" and s["addons"] == 1)

    def test_find_and_run(self):
        self.click("Find")
        self.until(lambda s: s["page"] == "find" and s["source"] == "hub" and not s["results"] and not s["query"])
        self.click("Vault catalog")
        self.until(lambda s: s["results"] == ["sample"])
        self.click("Fits graphics memory")
        self.until(lambda s: "larger" in s["results"])
        self.click("Find Strata models on Hugging Face")
        self.until(lambda s: s["source"] == "hub" and s["query"] == "Strata")
        self.click("Vault catalog")
        self.click("Search the model catalog")
        self.type_query("slow")
        time.sleep(.35)
        self.type_query("sample")
        self.until(lambda s: s["results"] == ["sample"])
        self.type_query("bad")
        self.until(lambda s: s["error"] == "Search failed")
        self.type_query("")
        self.until(lambda s: "sample" in s["results"])
        self.click("Hugging Face")
        self.click("Search")
        self.until(lambda s: s["results"] == ["remote"])
        self.assertFalse(self.ipc("click", "Download"))
        self.click("Inspect")
        self.click("Fine-tunes")
        self.click("LoRA adapters")
        self.until(lambda s: s["page"] == "addons" and s["addons"] == 1)
        self.click("Inspect")
        self.assertFalse(self.ipc("click", "Download"))
        self.click("‹ Back to Find")
        self.click("Download")
        self.until(lambda s: s["busy"])
        self.click("My models")
        self.until(lambda s: s["page"] == "library" and s["message"] == "download completed")
        self.click("Use model")
        self.click("Auto optimize")
        self.until(lambda s: s["page"] == "optimization" and s["optimization"].get("stage") == "Finished")
        self.click("Back")
        self.until(lambda s: s["options"]["engines"][0]["optimized"])
        self.click("Set up")
        self.until(lambda s: s["options"]["clients"][0]["configured_engines"])
        self.click("Open")
        self.until(lambda s: s["message"] == "open-client completed")
        self.click("Browse LoRA adapters")
        self.until(lambda s: s["page"] == "addons" and s["addons"] == 1)
        self.click("Inspect")
        self.click("Download")
        self.until(lambda s: s["options"]["adapters"])
        self.click("Attach")
        self.until(lambda s: s["options"]["adapters"][0]["selected"])
        self.click("Detach")
        self.until(lambda s: not s["options"]["adapters"][0]["selected"])
        self.click("‹ Back to My models")
        self.click("Start model")
        self.until(lambda s: s["preview"].get("state") == "fits")
        self.click("Launch instance")
        self.until(lambda s: s["instances"] == 1)
        self.click("My models")
        self.click("Stop")
        self.until(lambda s: s["instances"] == 0)


if __name__ == "__main__":
    unittest.main()
