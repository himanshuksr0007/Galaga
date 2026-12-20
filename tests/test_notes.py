"""Exercise note/notes.py without a desktop: save/read round-trip,
version-checked writes, symlink refusal, search, reminder wording.
Run: python3 -m unittest tests.test_notes
"""
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import unittest

HELPER = (Path(__file__).resolve().parents[1]
          / "config/quickshell/galaga/note/notes.py")


class NotesTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name) / "Notes"

    def run_helper(self, *args, stdin=""):
        return subprocess.run(
            [sys.executable, str(HELPER), *args], input=stdin,
            capture_output=True, text=True, timeout=30)

    def save_new(self, text):
        out = self.run_helper("save", str(self.dir), "", "", stdin=text)
        self.assertEqual(out.returncode, 0, out.stderr)
        return json.loads(out.stdout)

    def test_save_read_list_round_trip(self):
        saved = self.save_new("shopping\nmilk\n")
        self.assertTrue(saved["name"].endswith(".md"))
        # the folder is created 0700 on first save, the note 0600
        self.assertEqual(stat.S_IMODE(self.dir.stat().st_mode), 0o700)
        self.assertEqual(
            stat.S_IMODE((self.dir / saved["name"]).stat().st_mode), 0o600)
        out = self.run_helper("read", str(self.dir), saved["name"])
        self.assertEqual(json.loads(out.stdout)["text"], "shopping\nmilk\n")
        out = self.run_helper("list", str(self.dir), "milk")
        notes = json.loads(out.stdout)
        self.assertEqual([n["title"] for n in notes], ["shopping"])
        out = self.run_helper("list", str(self.dir), "absent")
        self.assertEqual(json.loads(out.stdout), [])

    def test_list_missing_folder_is_empty_and_creates_nothing(self):
        out = self.run_helper("list", str(self.dir), "")
        self.assertEqual(json.loads(out.stdout), [])
        self.assertFalse(self.dir.exists())

    def test_stale_version_refuses_to_overwrite(self):
        saved = self.save_new("first\n")
        (self.dir / saved["name"]).write_text("edited outside\n")
        out = self.run_helper("save", str(self.dir), saved["name"],
                              saved["version"], stdin="panel text\n")
        self.assertEqual(out.returncode, 3)
        self.assertEqual((self.dir / saved["name"]).read_text(),
                         "edited outside\n")
        # no temp file left behind
        self.assertEqual([p.name for p in self.dir.iterdir()],
                         [saved["name"]])

    def test_symlinked_note_and_folder_are_refused(self):
        saved = self.save_new("real\n")
        link = self.dir / "link.md"
        link.symlink_to(self.dir / saved["name"])
        out = self.run_helper("read", str(self.dir), "link.md")
        self.assertNotEqual(out.returncode, 0)
        out = self.run_helper("list", str(self.dir), "")
        self.assertEqual([n["name"] for n in json.loads(out.stdout)],
                         [saved["name"]])
        folder_link = Path(self.tmp.name) / "NotesLink"
        folder_link.symlink_to(self.dir, target_is_directory=True)
        out = self.run_helper("list", str(folder_link), "")
        self.assertNotEqual(out.returncode, 0)

    def test_bad_names_are_refused(self):
        self.save_new("x\n")
        for name in ("../escape.md", "noext", ".hidden.md", "a/b.md"):
            out = self.run_helper("read", str(self.dir), name)
            self.assertNotEqual(out.returncode, 0, name)

    def test_reminder_wording_and_missing_note(self):
        saved = self.save_new("call the bank\n")
        shim = Path(self.tmp.name) / "bin"
        shim.mkdir()
        log = Path(self.tmp.name) / "notify.log"
        (shim / "notify-send").write_text(
            f'#!/bin/sh\nprintf "%s\\n" "$@" > {log}\n')
        (shim / "notify-send").chmod(0o755)
        env = dict(os.environ, PATH=f"{shim}:{os.environ['PATH']}")
        out = subprocess.run(
            [sys.executable, str(HELPER), "remind", str(self.dir),
             "gone.md", saved["name"]],
            capture_output=True, text=True, timeout=30, env=env)
        self.assertEqual(out.returncode, 0, out.stderr)
        args = log.read_text().splitlines()
        self.assertEqual(args[:2], ["-a", "Galaga"])
        self.assertEqual(args[-2:], ["Note reminder", "call the bank"])


if __name__ == "__main__":
    unittest.main()
