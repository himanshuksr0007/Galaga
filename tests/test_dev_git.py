"""The git piece must never run commands a repo configures.

Builds a hostile repo -- a clean filter, an fsmonitor, a hooks path, a
pager and an included config that adds another filter, every one of them
touching a marker file -- then reads it the way services/Dev.qml does:
dev-status.sh under the safe environment. Nothing may execute, and the
read must come back guarded (branch only). A plain repo still reports
its changes, and a filter in the user's own global config does not trip
the guard. Run: python3 -m unittest tests.test_dev_git
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "config/quickshell/galaga/services/dev-status.sh"

# the same overrides Dev.qml's safeEnv sets
SAFE_ENV = {
    "GIT_CONFIG_COUNT": "7",
    "GIT_CONFIG_KEY_0": "core.fsmonitor", "GIT_CONFIG_VALUE_0": "false",
    "GIT_CONFIG_KEY_1": "log.showSignature", "GIT_CONFIG_VALUE_1": "false",
    "GIT_CONFIG_KEY_2": "core.hooksPath", "GIT_CONFIG_VALUE_2": "/dev/null",
    "GIT_CONFIG_KEY_3": "core.pager", "GIT_CONFIG_VALUE_3": "cat",
    "GIT_CONFIG_KEY_4": "protocol.ext.allow", "GIT_CONFIG_VALUE_4": "never",
    "GIT_CONFIG_KEY_5": "credential.helper", "GIT_CONFIG_VALUE_5": "",
    "GIT_CONFIG_KEY_6": "status.submoduleSummary", "GIT_CONFIG_VALUE_6": "false",
    "GIT_NO_LAZY_FETCH": "1", "GIT_OPTIONAL_LOCKS": "0",
    "GIT_TERMINAL_PROMPT": "0",
}


def git(repo, *args, env=None):
    subprocess.run(["git", "-C", str(repo), *args], check=True,
                   env=env, capture_output=True, text=True)


class DevGitTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.home = base / "home"
        self.home.mkdir()
        # this sandbox wraps git and strips repo config itself, which would
        # hide whether Dev's own guard works; the fixture repo is ours and
        # its "evil" command only touches a marker, so use the real git
        real = Path("/usr/lib/git-core/git.real")
        path = os.environ["PATH"]
        if real.exists():
            shim = base / "bin"
            shim.mkdir()
            (shim / "git").symlink_to(real)
            path = f"{shim}:{path}"
        self.env = dict(os.environ, HOME=str(self.home), PATH=path,
                        GIT_CONFIG_GLOBAL=str(self.home / ".gitconfig"),
                        GIT_CONFIG_SYSTEM="/dev/null")
        self.repo = base / "repo"
        self.repo.mkdir()
        git(self.repo, "init", "-q", "-b", "main", env=self.env)
        git(self.repo, "config", "user.email", "t@example.com", env=self.env)
        git(self.repo, "config", "user.name", "t", env=self.env)
        (self.repo / "a.txt").write_text("one\n")
        git(self.repo, "add", "a.txt", env=self.env)
        git(self.repo, "commit", "-qm", "first", env=self.env)

    def status(self):
        env = dict(self.env, **SAFE_ENV)
        out = subprocess.run(["sh", str(SCRIPT), str(self.repo)],
                             env=env, capture_output=True, text=True,
                             timeout=30)
        self.assertEqual(out.returncode, 0, out.stderr)
        return out.stdout

    def test_plain_repo_reports_changes(self):
        (self.repo / "a.txt").write_text("two\n")
        (self.repo / "b.txt").write_text("new\n")
        out = self.status()
        self.assertIn("# branch.head main", out)
        self.assertNotIn("guarded=1", out)
        self.assertTrue(any(l.startswith("1 ") for l in out.splitlines()))
        self.assertTrue(any(l.startswith("? ") for l in out.splitlines()))

    def test_hostile_repo_runs_nothing(self):
        marker = Path(self.tmp.name) / "pwned"
        evil = f"touch {marker}"
        (self.repo / ".gitattributes").write_text("a.txt filter=evil\n")
        git(self.repo, "config", "filter.evil.clean", evil, env=self.env)
        git(self.repo, "config", "core.fsmonitor", evil, env=self.env)
        git(self.repo, "config", "core.hooksPath", str(self.repo), env=self.env)
        git(self.repo, "config", "core.pager", evil, env=self.env)
        # a second filter arriving through an included config file
        inc = Path(self.tmp.name) / "inc.gitconfig"
        inc.write_text(f"[filter \"sneaky\"]\n\tprocess = {evil}\n")
        git(self.repo, "config", "include.path", str(inc), env=self.env)
        (self.repo / "a.txt").write_text("two\n")
        out = self.status()
        self.assertFalse(marker.exists(), "repo-configured command ran")
        self.assertIn("guarded=1", out)
        self.assertIn("# branch.head main", out)

    def test_global_filter_does_not_guard(self):
        marker = Path(self.tmp.name) / "global-ran"
        with open(self.home / ".gitconfig", "w") as f:
            f.write(f"[filter \"mine\"]\n\tclean = touch {marker}; cat\n")
        out = self.status()
        self.assertNotIn("guarded=1", out)
        self.assertFalse(marker.exists())  # no attributes name it, so unused


if __name__ == "__main__":
    unittest.main()
