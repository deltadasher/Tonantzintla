import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

helper = Path(__file__).resolve().parents[1] / "src/libexec/directional-cursor-experiment.py"
spec = importlib.util.spec_from_file_location("directional_experiment", helper)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class DirectionalExperimentTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.experiment = module.Experiment(self.root / "config", self.root / "data", self.root / "home")
        self.experiment.launcher.parent.mkdir(parents=True)
        self.experiment.launcher.write_text("#!/bin/sh\n")
        self.experiment.launcher.chmod(0o755)
        self.experiment.artifact.parent.mkdir(parents=True)
        self.experiment.artifact.write_text("#!/bin/sh\n")
        self.experiment.artifact.chmod(0o755)
        self.custom_start = False

        def facts():
            if self.experiment.drop_in.is_file():
                start = f"argv[]=/bin/sh ... {self.experiment.link} ;"
                active_drop = str(self.experiment.drop_in)
            else:
                start = "argv[]=niri --session ;"
                active_drop = ""
            if self.custom_start:
                start = "argv[]=/usr/bin/niri --config /my/session.kdl ;"
            return {"LoadState": "loaded", "MainPID": "123", "ExecStart": start,
                    "DropInPaths": active_drop}

        for name, mocks in (
            ("live_niri", {"return_value": ("26.04 (stock)", 123, False)}),
            ("systemd_state", {"side_effect": facts}),
            ("stock_version", {"return_value": "26.04"}),
            ("reload_systemd", {}),
            ("ensure_build", {}),
        ):
            patched = patch.object(self.experiment, name, **mocks)
            self.addCleanup(patched.stop)
            patched.start()

    def test_status_is_read_only(self):
        before = sorted(str(path) for path in self.root.rglob("*"))
        state = self.experiment.inspect()
        self.assertTrue(state["supported"])
        self.assertFalse(state["prepared"])
        self.assertEqual(before, sorted(str(path) for path in self.root.rglob("*")))
        self.experiment.ensure_build.assert_not_called()
        self.experiment.reload_systemd.assert_not_called()

    def test_enable_then_undo_changes_only_the_next_login(self):
        state = self.experiment.change(True)
        self.assertTrue(state["prepared"])
        self.assertFalse(state["active"])
        self.assertTrue(self.experiment.link.is_symlink())
        self.assertEqual(self.experiment.preference.read_text(), "on\n")
        self.assertFalse(self.experiment.change(False)["prepared"])
        self.assertFalse(self.experiment.drop_in.exists())
        self.assertFalse(self.experiment.link.is_symlink())
        self.assertTrue(self.experiment.artifact.is_file())

    def test_failed_build_does_not_prepare_login(self):
        self.experiment.ensure_build.side_effect = ValueError("build failed")
        with self.assertRaisesRegex(ValueError, "build failed"):
            self.experiment.change(True)
        self.assertFalse(self.experiment.drop_in.exists())
        self.assertFalse(self.experiment.preference.exists())
        self.experiment.reload_systemd.assert_not_called()

    def test_custom_exec_start_is_preserved(self):
        self.custom_start = True
        self.assertFalse(self.experiment.inspect()["supported"])
        with self.assertRaisesRegex(ValueError, "custom launch command"):
            self.experiment.change(True)
        self.experiment.ensure_build.assert_not_called()

    def test_system_upgrade_keeps_undo_available(self):
        self.assertTrue(self.experiment.change(True)["prepared"])
        self.experiment.stock_version.return_value = "27.01"
        state = self.experiment.inspect()
        self.assertTrue(state["requested"])
        self.assertFalse(state["prepared"])
        self.assertFalse(state["supported"])
        self.assertFalse(self.experiment.change(False)["requested"])

    def test_failed_reload_restores_preference_and_login_files(self):
        self.experiment.preference.parent.mkdir(parents=True)
        self.experiment.preference.write_text("off\n")
        self.experiment.reload_systemd.side_effect = [ValueError("manager unavailable"), None]
        with self.assertRaisesRegex(ValueError, "manager unavailable"):
            self.experiment.change(True)
        self.assertEqual(self.experiment.preference.read_text(), "off\n")
        self.assertFalse(self.experiment.drop_in.exists())
        self.assertFalse(self.experiment.link.is_symlink())
