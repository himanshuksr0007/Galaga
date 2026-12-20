"""Default-apps helper fixtures: stubbed Gio, no desktop needed.

Covers candidate intersection (an app must handle every type in the
group), partial-apply reporting, terminal=true launching, and the
gi-missing fail-soft path the settings page and launch_app rely on.
"""
import importlib.util
import json
import os
import sys
import types
import unittest
from pathlib import Path
from unittest import mock

HELPER = Path(__file__).resolve().parent.parent / \
    "config/quickshell/galaga/app/system-apps.py"


class FakeApp:
    def __init__(self, app_id, name=None, show=True):
        self._id = app_id
        self._name = name or app_id
        self._show = show
        self.set_for = []

    def get_id(self):
        return self._id

    def get_display_name(self):
        return self._name

    def get_icon(self):
        return None

    def should_show(self):
        return self._show

    def set_as_default_for_type(self, mime):
        self.set_for.append(mime)
        if getattr(self, "sticks", True):
            FakeGio.defaults[mime] = self


class FakeGio:
    recommended = {}
    defaults = {}

    class ThemedIcon:
        pass

    class FileIcon:
        pass

    class DesktopAppInfo:
        registry = {}

        def __init__(self, app_id):
            self.app = self.registry.get(app_id)

        @classmethod
        def new(cls, app_id):
            info = cls(app_id)
            return info if info.app is not None else None

        def get_boolean(self, key):
            return bool(self.app.get(key))

        def get_commandline(self):
            return self.app.get("cmdline", "")

        def get_display_name(self):
            return self.app.get("name", "")

        def get_filename(self):
            return self.app.get("filename")

        def get_string(self, key):
            return self.app.get(key)

        def get_executable(self):
            return self.app.get("exe")

        def launch(self, files, ctx):
            self.app["launched"] = files
            return True

    class AppInfo:
        @staticmethod
        def get_recommended_for_type(mime):
            return FakeGio.recommended.get(mime, [])

        @staticmethod
        def get_default_for_type(mime, must_support_uris):
            return FakeGio.defaults.get(mime)

    class File:
        @staticmethod
        def new_for_path(path):
            return ("file", path)


class FakeGLib:
    class Error(Exception):
        pass

    @staticmethod
    def get_home_dir():
        return "/home/tester"


def load_helper(with_gi=True):
    gi = types.ModuleType("gi")
    repo = types.ModuleType("gi.repository")
    repo.Gio = FakeGio
    repo.GLib = FakeGLib
    gi.repository = repo
    saved = {k: sys.modules.get(k) for k in ("gi", "gi.repository")}
    if with_gi:
        sys.modules["gi"] = gi
        sys.modules["gi.repository"] = repo
    else:
        sys.modules["gi"] = None  # import gi -> ImportError
        sys.modules.pop("gi.repository", None)
    try:
        spec = importlib.util.spec_from_file_location("system_apps", HELPER)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod
    finally:
        for k, v in saved.items():
            if v is None:
                sys.modules.pop(k, None)
            else:
                sys.modules[k] = v


class SystemAppsTest(unittest.TestCase):
    def setUp(self):
        FakeGio.recommended = {}
        FakeGio.defaults = {}
        FakeGio.DesktopAppInfo.registry = {}
        self.mod = load_helper()

    def test_roles_exclude_sysmon_and_music(self):
        self.assertNotIn("sysmon", self.mod.TYPES)
        self.assertNotIn("music", self.mod.TYPES)
        for role in ("browser", "files", "editor", "mail", "pdf",
                     "images", "video", "mediaAudio"):
            self.assertIn(role, self.mod.TYPES)

    def test_candidates_must_handle_every_type(self):
        full = FakeApp("full.desktop", "Full")
        partial = FakeApp("partial.desktop", "Partial")
        for mime in self.mod.TYPES["browser"]:
            FakeGio.recommended[mime] = [full, partial]
        # partial does not claim xhtml: it drops out of the group
        FakeGio.recommended["application/xhtml+xml"] = [full]
        got = self.mod.candidates(self.mod.TYPES["browser"])
        self.assertEqual(list(got), ["full.desktop"])

    def test_snapshot_mixed_and_hidden_current_kept(self):
        a, b = FakeApp("a.desktop", "A"), FakeApp("b.desktop", "B", show=False)
        for mime in self.mod.TYPES["images"]:
            FakeGio.recommended[mime] = [a, b]
            FakeGio.defaults[mime] = a
        FakeGio.defaults["image/png"] = b
        role = self.mod.snapshot()["images"]
        self.assertTrue(role["mixed"])
        self.assertEqual(role["primary"]["id"], "a.desktop")
        # b is hidden but is a current default for one type: still offered
        self.assertEqual({c["id"] for c in role["choices"]},
                         {"a.desktop", "b.desktop"})

    def test_set_default_partial_apply_reported(self):
        app = FakeApp("a.desktop", "A")
        app.sticks = False  # a desktop override keeps the old defaults
        for mime in self.mod.TYPES["browser"]:
            FakeGio.recommended[mime] = [app]
        msg = self.mod.set_default("browser", "a.desktop")
        self.assertEqual(msg, "Desktop overrides · 0/4 types applied")
        self.assertEqual(app.set_for, list(self.mod.TYPES["browser"]))

    def test_set_default_rejects_app_outside_group(self):
        msg = self.mod.set_default("pdf", "nope.desktop")
        self.assertIn("can't open every file type", msg)

    def test_terminal_app_launches_inside_terminal(self):
        FakeGio.DesktopAppInfo.registry = {
            "edit.desktop": {"Terminal": True, "cmdline": "nvim %F",
                             "name": "Edit"},
        }
        with mock.patch.object(self.mod, "terminal_command",
                               return_value=["kitty", "-e"]), \
                mock.patch.object(self.mod.subprocess, "Popen") as popen:
            self.assertEqual(self.mod.launch_id("edit"), 0)
        argv = popen.call_args[0][0]
        self.assertEqual(argv, ["kitty", "-e", "nvim"])

    def test_launch_id_unknown_app_fails(self):
        self.assertEqual(self.mod.launch_id("missing"), 1)

    def test_terminal_command_reads_galaga_apps_pick(self):
        import tempfile
        with tempfile.TemporaryDirectory() as td:
            pick = Path(td) / "rice" / "galaga-apps" / "terminal"
            pick.parent.mkdir(parents=True)
            pick.write_text("foot.desktop\n")
            FakeGio.DesktopAppInfo.registry = {
                "foot.desktop": {"exe": "/usr/bin/foot"},
            }
            with mock.patch.dict(os.environ, {"XDG_STATE_HOME": td}):
                self.assertEqual(self.mod.terminal_command(),
                                 ["/usr/bin/foot", "-e"])

    def test_read_json_shape(self):
        import io
        from contextlib import redirect_stdout
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(self.mod.main(["read"]), 0)
        data = json.loads(out.getvalue())
        self.assertEqual(data["error"], "")
        self.assertIn("browser", data["roles"])

    def test_missing_gi_fails_soft(self):
        mod = load_helper(with_gi=False)
        self.assertIsNone(mod.Gio)
        self.assertEqual(mod.main(["read"]), 1)
        self.assertEqual(mod.main(["launch-id", "x"]), 1)


if __name__ == "__main__":
    unittest.main()
