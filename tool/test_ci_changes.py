from pathlib import Path
import subprocess
import tempfile
import unittest

from ci_changes import (
    ZERO_SHA,
    changed_files_from_env,
    is_docs_only_path,
    should_run_code_checks,
)


class CiChangesTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def _git(self, *args) -> str:
        result = subprocess.run(
            ["git", "-C", str(self.root), *args],
            check=True,
            capture_output=True,
            text=True,
        )
        return result.stdout.strip()

    def _init_repo(self) -> str:
        self._git("init", "-q")
        self._git("config", "user.email", "test@example.com")
        self._git("config", "user.name", "Test")
        (self.root / "README.md").write_text("# App\n", encoding="utf-8")
        (self.root / "lib").mkdir()
        (self.root / "lib" / "main.dart").write_text("void main() {}\n", encoding="utf-8")
        self._git("add", ".")
        self._git("commit", "-m", "initial")
        return self._git("rev-parse", "HEAD")

    def test_docs_and_metadata_paths_are_classified_safe(self):
        safe_paths = [
            "README.md",
            "README.ru.md",
            "ROADMAP.md",
            "CHANGELOG.md",
            "AGENTS.md",
            ".gitignore",
            "LICENSE",
            "docs/notes.md",
            ".github/ISSUE_TEMPLATE/bug.md",
            ".github/PULL_REQUEST_TEMPLATE.md",
        ]
        for path in safe_paths:
            with self.subTest(path=path):
                self.assertTrue(is_docs_only_path(path))
        self.assertFalse(should_run_code_checks(safe_paths))

    def test_code_build_test_and_workflow_paths_require_ci(self):
        code_paths = [
            "lib/main.dart",
            "test/widget_test.dart",
            "test/fixtures/modernization-m0.md",
            "android/app/build.gradle.kts",
            "pubspec.yaml",
            "pubspec.lock",
            ".fvmrc",
            "tool/ci_changes.py",
            ".github/workflows/android-ci.yml",
            ".github/scripts/retry-transient.sh",
            "assets/icon.png",
        ]
        for path in code_paths:
            with self.subTest(path=path):
                self.assertFalse(is_docs_only_path(path))
                self.assertTrue(should_run_code_checks(["README.md", path]))

    def test_none_paths_fails_safe_to_running_checks(self):
        self.assertTrue(should_run_code_checks(None))
        self.assertFalse(should_run_code_checks([]))

    def test_pull_request_diff_detects_docs_only_vs_code(self):
        base = self._init_repo()
        (self.root / "README.md").write_text("# Updated\n", encoding="utf-8")
        self._git("add", "README.md")
        self._git("commit", "-m", "docs")
        head_docs = self._git("rev-parse", "HEAD")

        paths = changed_files_from_env(
            self.root,
            {
                "GITHUB_EVENT_NAME": "pull_request",
                "PR_BASE_SHA": base,
                "PR_HEAD_SHA": head_docs,
            },
        )
        self.assertEqual(paths, ["README.md"])
        self.assertFalse(should_run_code_checks(paths))

        (self.root / "lib" / "main.dart").write_text("void main() { print(1); }\n", encoding="utf-8")
        self._git("add", "lib/main.dart")
        self._git("commit", "-m", "code")
        head_code = self._git("rev-parse", "HEAD")

        paths_code = changed_files_from_env(
            self.root,
            {
                "GITHUB_EVENT_NAME": "pull_request",
                "PR_BASE_SHA": base,
                "PR_HEAD_SHA": head_code,
            },
        )
        self.assertEqual(paths_code, ["README.md", "lib/main.dart"])
        self.assertTrue(should_run_code_checks(paths_code))

    def test_push_new_branch_or_dispatch_runs_full_checks(self):
        sha = self._init_repo()
        self.assertIsNone(
            changed_files_from_env(
                self.root,
                {
                    "GITHUB_EVENT_NAME": "push",
                    "PUSH_BEFORE_SHA": ZERO_SHA,
                    "GITHUB_SHA": sha,
                },
            )
        )
        self.assertIsNone(
            changed_files_from_env(
                self.root,
                {"GITHUB_EVENT_NAME": "workflow_dispatch"},
            )
        )
