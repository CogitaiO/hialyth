import base64
import hashlib
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import unittest
import zipfile

from android_release import (
    ABIS,
    package_apks,
    prepare_signing,
    prepare_version,
    read_version,
    validate_build_number,
)


class AndroidReleaseTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def test_tag_matches_pubspec_version(self):
        pubspec = self.root / "pubspec.yaml"
        pubspec.write_text("name: example\nversion: 0.2.0+2\n")
        self.assertEqual(read_version(pubspec, "v0.2.0"), "0.2.0")
        with self.assertRaises(ValueError):
            read_version(pubspec, "v0.3.0")

    def test_prerelease_version_is_supported(self):
        pubspec = self.root / "pubspec.yaml"
        pubspec.write_text("version: 0.2.0-beta.1+2\n")
        self.assertEqual(read_version(pubspec, "v0.2.0-beta.1"), "0.2.0-beta.1")

    def test_missing_or_zero_build_number_is_rejected(self):
        pubspec = self.root / "pubspec.yaml"
        for version in ("0.2.0", "0.2.0+0", "not-a-version"):
            with self.subTest(version=version):
                pubspec.write_text(f"version: {version}\n")
                with self.assertRaises(ValueError):
                    read_version(pubspec)


    def _git(self, *args):
        subprocess.run(
            ["git", "-C", str(self.root), *args],
            check=True,
            capture_output=True,
            text=True,
        )

    def _release(self, version, tag):
        pubspec = self.root / "pubspec.yaml"
        pubspec.write_text(f"name: example\nversion: {version}\n")
        self._git("add", "pubspec.yaml")
        self._git("commit", "-m", f"release {tag}")
        self._git("tag", tag)
        return pubspec

    def _repository(self):
        self._git("init", "-q")
        self._git("config", "user.email", "test@example.com")
        self._git("config", "user.name", "Test")
        pubspec = self.root / "pubspec.yaml"
        pubspec.write_text("name: example\nversion: 0.5.0+5\n")
        self._git("add", "pubspec.yaml")
        self._git("commit", "-m", "initial")
        self._git("tag", "v0.5.0")
        return pubspec

    def test_build_number_must_increase_over_existing_tags(self):
        pubspec = self._repository()
        self._release("0.6.0-beta.1+6", "v0.6.0-beta.1")

        pubspec.write_text("version: 0.6.0-beta.2+7\n")
        self.assertEqual(validate_build_number(pubspec, self.root), 7)

        pubspec.write_text("version: 0.6.0-beta.2+6\n")
        with self.assertRaisesRegex(ValueError, "greater than build number 6"):
            validate_build_number(pubspec, self.root)

        pubspec.write_text("version: 0.6.0+6\n")
        with self.assertRaisesRegex(ValueError, "greater than build number 6"):
            validate_build_number(pubspec, self.root)

        pubspec.write_text("version: 0.6.0+7\n")
        self.assertEqual(validate_build_number(pubspec, self.root), 7)

    def test_promote_then_increment_stable_versions(self):
        self._repository()
        pubspec = self._release("0.7.0-beta.2+8", "v0.7.0-beta.2")
        for bump, expected in [
            ("stable", "0.7.0+9"),
            ("patch", "0.7.1+10"),
            ("patch", "0.7.2+11"),
            ("minor", "0.8.0+12"),
            ("major", "1.0.0+13"),
        ]:
            with self.subTest(bump=bump, expected=expected):
                original = pubspec.read_text()
                self.assertEqual(prepare_version(self.root, bump, dry_run=True), expected)
                self.assertEqual(pubspec.read_text(), original)
                self.assertEqual(prepare_version(self.root, bump), expected)
                self.assertEqual(pubspec.read_text(), f"name: example\nversion: {expected}\n")
                validate_build_number(pubspec, self.root)
                self._release(expected, "v" + expected.split("+")[0])

    def test_prepare_accounts_for_build_consumed_by_a_newer_tag(self):
        self._repository()
        pubspec = self._release("0.7.0-beta.2+8", "v0.7.0-beta.2")
        pubspec.write_text("version: 0.7.0-beta.1+7\n")
        self.assertEqual(prepare_version(self.root, "stable"), "0.7.0+9")

    def test_prepare_beta_from_stable_and_current_beta(self):
        pubspec = self._repository()
        original = pubspec.read_text()
        self.assertEqual(
            prepare_version(self.root, "beta", dry_run=True), "0.5.1-beta.1+6"
        )
        self.assertEqual(pubspec.read_text(), original)
        self.assertEqual(prepare_version(self.root, "beta"), "0.5.1-beta.1+6")
        self.assertEqual(
            pubspec.read_text(), "name: example\nversion: 0.5.1-beta.1+6\n"
        )
        validate_build_number(pubspec, self.root)
        self._release("0.5.1-beta.1+6", "v0.5.1-beta.1")

        original = pubspec.read_text()
        self.assertEqual(
            prepare_version(self.root, "beta", dry_run=True), "0.5.1-beta.2+7"
        )
        self.assertEqual(pubspec.read_text(), original)
        self.assertEqual(prepare_version(self.root, "beta"), "0.5.1-beta.2+7")
        self.assertEqual(
            pubspec.read_text(), "name: example\nversion: 0.5.1-beta.2+7\n"
        )
        validate_build_number(pubspec, self.root)

    def test_prepare_beta_uses_global_build_number_from_all_tags(self):
        pubspec = self._repository()
        pubspec = self._release("0.6.0-beta.1+9", "v0.6.0-beta.1")
        pubspec.write_text("version: 0.6.0-beta.1+7\n")
        self.assertEqual(
            prepare_version(self.root, "beta"), "0.6.0-beta.2+10"
        )

    def test_prepare_beta_refuses_stale_or_reused_versions(self):
        pubspec = self._repository()
        pubspec = self._release("0.5.1-beta.1+6", "v0.5.1-beta.1")
        pubspec = self._release("0.5.1-beta.2+7", "v0.5.1-beta.2")
        pubspec.write_text("version: 0.5.1-beta.1+6\n")
        original = pubspec.read_text()
        with self.assertRaisesRegex(ValueError, "v0.5.1-beta.2"):
            prepare_version(self.root, "beta")
        self.assertEqual(pubspec.read_text(), original)

        pubspec.write_text("version: 0.5.0+5\n")
        with self.assertRaisesRegex(ValueError, "v0.5.1-beta.1"):
            prepare_version(self.root, "beta")
        self.assertEqual(pubspec.read_text(), "version: 0.5.0+5\n")

        pubspec.write_text("version: 0.5.0-rc.1+5\n")
        with self.assertRaisesRegex(ValueError, "stable or a X.Y.Z-beta.N"):
            prepare_version(self.root, "beta")
        self.assertEqual(pubspec.read_text(), "version: 0.5.0-rc.1+5\n")

    def test_prepare_beta_refuses_stable_tag_for_target_patch(self):
        pubspec = self._repository()
        pubspec = self._release("0.5.1+6", "v0.5.1")
        pubspec.write_text("version: 0.5.0+5\n")
        with self.assertRaisesRegex(ValueError, "v0.5.1"):
            prepare_version(self.root, "beta")
        self.assertEqual(pubspec.read_text(), "version: 0.5.0+5\n")

    def test_prepare_beta_cli_dry_run_and_write(self):
        pubspec = self._repository()
        original = pubspec.read_text()
        command = [
            sys.executable,
            str(Path(__file__).with_name("android_release.py")),
            "prepare",
            "beta",
        ]
        result = subprocess.run(
            [*command, "--dry-run"],
            cwd=self.root,
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("version=0.5.1-beta.1+6", result.stdout)
        self.assertIn("tag=v0.5.1-beta.1", result.stdout)
        self.assertEqual(pubspec.read_text(), original)
        result = subprocess.run(command, cwd=self.root, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            pubspec.read_text(), "name: example\nversion: 0.5.1-beta.1+6\n"
        )

    def test_stable_releases_cannot_move_backwards_or_repeat(self):
        self._repository()
        pubspec = self._release("0.7.1+10", "v0.7.1")
        with self.assertRaisesRegex(ValueError, "Already stable"):
            prepare_version(self.root, "stable")
        pubspec.write_text("version: 0.7.0+11\n")
        with self.assertRaisesRegex(ValueError, "v0.7.1"):
            prepare_version(self.root, "patch")
        with self.assertRaisesRegex(ValueError, "v0.7.1"):
            validate_build_number(pubspec, self.root, "v0.7.0")
        self.assertEqual(pubspec.read_text(), "version: 0.7.0+11\n")

    def test_current_tag_is_not_compared_with_itself(self):
        pubspec = self._repository()
        pubspec.write_text("version: 0.5.0+5\n")
        self.assertEqual(
            validate_build_number(pubspec, self.root, "v0.5.0"),
            5,
        )
        with self.assertRaisesRegex(ValueError, "v0.5.0"):
            validate_build_number(pubspec, self.root)

    def test_working_tree_version_is_checked_against_tagged_pubspecs(self):
        pubspec = self._repository()
        self._release("0.6.0+8", "v0.6.0")
        pubspec.write_text("version: 0.6.0+8\n")
        with self.assertRaisesRegex(ValueError, "v0.6.0"):
            validate_build_number(pubspec, self.root)
        pubspec.write_text("version: 0.6.1+9\n")
        self.assertEqual(validate_build_number(pubspec, self.root), 9)

    def test_version_command_rejects_stale_build_number(self):
        pubspec = self._repository()
        pubspec.write_text("version: 0.5.0+5\n")
        result = subprocess.run(
            [sys.executable, str(Path(__file__).with_name("android_release.py")), "version"],
            cwd=self.root,
            env={**os.environ, "RELEASE_TAG": "v0.5.0"},
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        result = subprocess.run(
            [sys.executable, str(Path(__file__).with_name("android_release.py")), "version"],
            cwd=self.root,
            env={**os.environ, "RELEASE_TAG": ""},
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("v0.5.0", result.stderr)

    def test_signing_requires_every_setting(self):
        with self.assertRaisesRegex(ValueError, "Missing Android signing secrets"):
            prepare_signing({}, self.root)
        self.assertEqual(list(self.root.iterdir()), [])

    def test_signing_key_is_private_and_unique(self):
        settings = {
            "ANDROID_KEYSTORE_BASE64": base64.b64encode(b"test-keystore").decode(),
            "ANDROID_KEYSTORE_PASSWORD": "test-only",
            "ANDROID_KEY_ALIAS": "test",
            "ANDROID_KEY_PASSWORD": "test-only",
        }
        first = prepare_signing(settings, self.root)
        second = prepare_signing(settings, self.root)
        self.assertNotEqual(first, second)
        self.assertEqual(first.read_bytes(), b"test-keystore")
        self.assertEqual(stat.S_IMODE(first.stat().st_mode), 0o600)
        settings["ANDROID_KEYSTORE_BASE64"] = "not-base64!"
        with self.assertRaisesRegex(ValueError, "valid base64"):
            prepare_signing(settings, self.root)

    def test_packaging_needs_all_architectures(self):
        source = self.root / "source"
        source.mkdir()
        (source / "app-arm64-v8a-release.apk").write_bytes(b"test-apk")
        destination = self.root / "dist"
        with self.assertRaises(ValueError):
            package_apks(source, destination, "0.2.0")
        self.assertFalse(destination.exists())

    def make_apks(self, empty=None, omit=None):
        source = self.root / "source"
        source.mkdir(exist_ok=True)
        for abi in ABIS:
            libs = [
                "app", "flutter", "isar", "mpv", "mediakitandroidhelper",
                "dartjni", "datastore_shared_counter",
            ]
            if abi == "arm64-v8a":
                libs.append("archive")
            with zipfile.ZipFile(source / f"app-{abi}-release.apk", "w") as apk:
                for name in libs:
                    if (abi, name) != omit:
                        apk.writestr(
                            f"lib/{abi}/lib{name}.so",
                            b"" if (abi, name) == empty else b"fixture",
                        )
        return source

    def test_rejects_incomplete_native_runtime_before_copying_any_split(self):
        destination = self.root / "dist"
        for problem, abi, name in [
            ("omit", "arm64-v8a", "archive"),
            ("empty", "x86_64", "mpv"),
            ("omit", "armeabi-v7a", "isar"),
        ]:
            with self.subTest(abi=abi, name=name):
                source = self.make_apks(**{problem: (abi, name)})
                with self.assertRaisesRegex(ValueError, f"lib/{abi}/lib{name}.so"):
                    package_apks(source, destination, "0.2.0")
                self.assertFalse(destination.exists())

    def test_rejects_an_apk_with_the_wrong_abi(self):
        source = self.make_apks()
        (source / "app-x86_64-release.apk").write_bytes(
            (source / "app-arm64-v8a-release.apk").read_bytes()
        )
        with self.assertRaisesRegex(ValueError, "lib/x86_64/libflutter.so"):
            package_apks(source, self.root / "dist", "0.2.0")

    def test_rejects_a_nonempty_corrupt_apk(self):
        source = self.make_apks()
        (source / "app-arm64-v8a-release.apk").write_bytes(b"not an apk")
        with self.assertRaisesRegex(ValueError, "invalid APK archive"):
            package_apks(source, self.root / "dist", "0.2.0")

    def test_packaging_preserves_apks_and_writes_verifiable_checksums(self):
        source = self.make_apks()
        destination = self.root / "dist"
        package_apks(source, destination, "0.2.0")
        checksums = (destination / "SHA256SUMS").read_text().splitlines()
        self.assertEqual(len(checksums), 3)
        for row in checksums:
            digest, name = row.split("  ")
            self.assertEqual(
                hashlib.sha256((destination / name).read_bytes()).hexdigest(), digest
            )
        self.assertEqual(len(list(destination.glob("*.apk"))), 3)


if __name__ == "__main__":
    unittest.main()
