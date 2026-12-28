import contextlib
import io
import json
import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import jtb


class PolicyTests(unittest.TestCase):
    def test_profiles(self):
        for name in jtb.REGISTRY:
            for preset in ("minimal", "privacy", "no-ai", "full"):
                with self.subTest(name=name, preset=preset):
                    settings = jtb.select(name, preset)
                    files = jtb.artifacts(name, settings)
                    self.assertTrue(settings)
                    for path, data in files.items():
                        if path.endswith(".json"):
                            doc = json.loads(data)
                            self.assertEqual(doc.get("policies", doc), settings)
                        if path.endswith(".mobileconfig"):
                            for payload in plistlib.loads(data)["PayloadContent"]:
                                for key, value in settings.items():
                                    self.assertEqual(payload[key], value)
                    for path, _ in jtb.flatten(settings):
                        key = path.split("\\")[-1]
                        self.assertIn(f'"{key}"=-'.encode(), files["uninstall.reg"])

    def test_shared_isolation(self):
        base = jtb.select("chromium", "full")
        self.assertNotIn("BraveRewardsDisabled", base)
        self.assertNotIn("GeminiSettings", base)
        self.assertNotIn("CopilotPageContext", base)
        for name in ("chrome", "brave", "edge"):
            self.assertLessEqual(jtb.select(name, "full", shared=True).keys(), base.keys())
        self.assertNotIn("DevToolsGenAiSettings", jtb.select("edge", "no-ai"))
        self.assertNotIn("BuiltInDnsClientEnabled", jtb.select("brave", "privacy"))
        with self.assertRaises(ValueError):
            jtb.select("chromium", "custom", ["BraveTalkDisabled"])
        with self.assertRaises(ValueError):
            jtb.select("firefox", "full", shared=True)

    def test_fork_identifiers(self):
        settings = jtb.select("chromium", "custom", ["DefaultBrowserSettingEnabled"])
        files = jtb.artifacts("chromium", settings, r"Vendor\Browser", "com.vendor.browser")
        self.assertIn(b"Policies\\Vendor\\Browser]", files["install.reg"])
        profile = plistlib.loads(files["chromium.mobileconfig"])
        self.assertEqual(profile["PayloadContent"][0]["PayloadType"], "com.vendor.browser")
        self.assertEqual(json.loads(files["managed_policies.json"]), {"DefaultBrowserSettingEnabled": False})
        with self.assertRaises(ValueError):
            jtb.artifacts("chromium", settings, "Invalid]\n[other")

    def test_audit_and_preview_do_not_write(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "example.json"
            path.write_text('{"DefaultBrowserSettingEnabled": true}')
            data = path.read_bytes()
            for action, word in [("audit", "CONFLICT"), ("dry-run", "CHANGE")]:
                result = subprocess.run([sys.executable, str(jtb.ROOT / "jtb.py"), action,
                                         "chromium", "--current", tmp, "--strict"],
                                        cwd=tmp, text=True, capture_output=True)
                self.assertEqual(result.returncode, 1)
                self.assertIn(word, result.stdout)
                self.assertEqual(list(Path(tmp).iterdir()), [path])
                self.assertEqual(path.read_bytes(), data)

    def test_conflicts_across_sources_and_types(self):
        output = io.StringIO()
        sources = [("first", {"One": False, "Two": 1}), ("second", {"One": 0, "Two": 2})]
        with contextlib.redirect_stdout(output):
            self.assertEqual(jtb.report({"One": False, "Two": 1}, sources, False), 2)
        self.assertIn("second=", output.getvalue())

    def test_browser_export(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "export.json"
            path.write_text('{"policyValues":{"chrome":{"policies":{"Test":{"value":false}}}}}')
            self.assertEqual(list(jtb.read_file(path, "chromium"))[0][1], {"Test": False})
