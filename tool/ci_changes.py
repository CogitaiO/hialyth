from __future__ import annotations

import os
from pathlib import Path, PurePosixPath
import subprocess
import sys
from typing import Mapping


ZERO_SHA = "0" * 40

SAFE_ROOT_FILES = frozenset({
    ".gitignore",
    ".gitattributes",
    ".editorconfig",
    "LICENSE",
    "COPYING",
    "opencode.json",
})

SAFE_PREFIXES = (
    "docs/",
    ".github/ISSUE_TEMPLATE/",
    ".github/PULL_REQUEST_TEMPLATE/",
    ".agents/",
    ".vscode/",
    ".opencode/",
)


def is_docs_only_path(path: str) -> bool:
    norm = path.replace("\\", "/").strip()
    while norm.startswith("./"):
        norm = norm[2:]
    if not norm:
        return False

    posix = PurePosixPath(norm)
    is_root = posix.parent == PurePosixPath(".")

    if is_root and norm.endswith(".md"):
        return True
    if is_root and (
        norm in SAFE_ROOT_FILES
        or norm.startswith("LICENSE.")
        or norm.startswith("COPYING.")
    ):
        return True
    if norm.startswith(SAFE_PREFIXES):
        return True
    if posix.parent == PurePosixPath(".github") and norm.endswith(".md"):
        return True

    return False


def should_run_code_checks(paths: list[str] | None) -> bool:
    if paths is None:
        return True
    return any(not is_docs_only_path(path) for path in paths)


def _commit_exists(repo_root: Path, rev: str) -> bool:
    result = subprocess.run(
        ["git", "-C", str(repo_root), "cat-file", "-e", f"{rev}^{{commit}}"],
        capture_output=True,
        text=True,
    )
    return result.returncode == 0


def _git_diff_names(repo_root: Path, spec_args: list[str]) -> list[str] | None:
    result = subprocess.run(
        ["git", "-C", str(repo_root), "diff", "-z", "--name-only", *spec_args],
        capture_output=True,
    )
    if result.returncode != 0:
        return None
    raw = result.stdout.decode("utf-8", errors="replace")
    return [entry for entry in raw.split("\0") if entry]


def changed_files_from_env(repo_root: Path, env: Mapping[str, str]) -> list[str] | None:
    event = env.get("GITHUB_EVENT_NAME", "").strip()
    if event == "pull_request":
        base = env.get("PR_BASE_SHA", "").strip()
        head = env.get("PR_HEAD_SHA", "").strip()
        if not base or not head:
            return None
        if not (_commit_exists(repo_root, base) and _commit_exists(repo_root, head)):
            return None
        return _git_diff_names(repo_root, [f"{base}...{head}"])

    if event == "push":
        before = env.get("PUSH_BEFORE_SHA", "").strip()
        sha = env.get("GITHUB_SHA", "").strip()
        if not before or before == ZERO_SHA or not sha:
            return None
        if not (_commit_exists(repo_root, before) and _commit_exists(repo_root, sha)):
            return None
        return _git_diff_names(repo_root, [before, sha])

    return None


def main(argv: list[str] | None = None) -> int:
    _ = argv
    repo_root = Path(os.environ.get("GITHUB_WORKSPACE") or Path.cwd())
    paths = changed_files_from_env(repo_root, os.environ)
    run_code = should_run_code_checks(paths)
    value = "true" if run_code else "false"

    output_path = os.environ.get("GITHUB_OUTPUT")
    if output_path:
        with open(output_path, "a", encoding="utf-8") as fh:
            fh.write(f"code={value}\n")

    if paths is None:
        print(f"code={value} (full checks required for this event or fallback)")
    elif not paths:
        print(f"code={value} (no changed files)")
    else:
        preview = ", ".join(paths[:10])
        suffix = f" (+{len(paths) - 10} more)" if len(paths) > 10 else ""
        print(f"code={value} ({len(paths)} changed: {preview}{suffix})")

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
