#!/usr/bin/env python3
"""Lint only newly added/changed Swift lines, not untouched legacy code."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

SWIFTLINT_IMAGE = os.environ.get("SWIFTLINT_IMAGE", "ghcr.io/realm/swiftlint:0.65.1")
ZERO_SHA = "0" * 40
HUNK_RE = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")


def run(cmd: list[str], check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, check=check, text=True, capture_output=True)


def resolve_before_sha(explicit: str | None) -> str | None:
    if explicit and explicit != ZERO_SHA:
        probe = run(["git", "cat-file", "-e", f"{explicit}^{{commit}}"], check=False)
        if probe.returncode == 0:
            return explicit
    parent = run(["git", "rev-parse", "HEAD^"], check=False)
    if parent.returncode == 0:
        return parent.stdout.strip()
    return None


def parse_added_lines(diff_text: str) -> dict[str, set[int]]:
    added: dict[str, set[int]] = {}
    path: str | None = None
    new_line = 0
    for raw in diff_text.splitlines():
        if raw.startswith("+++ b/"):
            path = raw[6:]
            if path == "/dev/null":
                path = None
            else:
                added.setdefault(path, set())
            continue
        if path is None:
            continue
        hunk = HUNK_RE.match(raw)
        if hunk:
            new_line = int(hunk.group(1))
            continue
        if raw.startswith("+") and not raw.startswith("+++"):
            added[path].add(new_line)
            new_line += 1
            continue
        if raw.startswith("-") and not raw.startswith("---"):
            continue
        if raw.startswith("\\"):
            continue
        if raw.startswith("diff ") or raw.startswith("index ") or raw.startswith("new file") or raw.startswith("rename "):
            continue
        new_line += 1
    return {path: lines for path, lines in added.items() if lines}


def github_message(level: str, file: str, line: int, col: int, text: str) -> None:
    escaped = text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    print(f"::{level} file={file},line={line},col={col}::{escaped}")


def repo_relative(path: str, workspace: Path) -> str:
    candidate = Path(path)
    try:
        return str(candidate.resolve().relative_to(workspace.resolve()))
    except Exception:
        return path.lstrip("./")


def main() -> int:
    workspace = Path(os.environ.get("GITHUB_WORKSPACE", os.getcwd()))
    os.chdir(workspace)

    before = resolve_before_sha(os.environ.get("SWIFTLINT_BEFORE_SHA") or os.environ.get("GITHUB_EVENT_BEFORE"))
    if not before:
        print("No parent commit to diff against; skipping SwiftLint for new code.")
        return 0

    after = os.environ.get("GITHUB_SHA") or "HEAD"
    diff = run(
        ["git", "diff", "-U0", "--diff-filter=ACMR", before, after, "--", "*.swift"],
        check=False,
    )
    if diff.returncode != 0:
        print(diff.stderr.strip() or "git diff failed", file=sys.stderr)
        return 1

    added_lines = parse_added_lines(diff.stdout)
    swift_files = sorted(
        path
        for path in added_lines
        if path.endswith(".swift")
        and (path.startswith("SiliconLabsApp/") or path.startswith("BlueGeckoTests/"))
    )
    if not swift_files:
        print("No new or changed Swift lines in app/test sources; SwiftLint skipped.")
        return 0

    print(f"Linting {len(swift_files)} Swift file(s) on newly added/changed lines only.")
    for path in swift_files:
        print(f"  {path} ({len(added_lines[path])} new line(s))")

    docker = [
        "docker",
        "run",
        "--rm",
        "--volume",
        f"{workspace}:/workspace",
        "--workdir",
        "/workspace",
        SWIFTLINT_IMAGE,
        "lint",
        "--reporter",
        "json",
        "--quiet",
        "--force-exclude",
        "--",
        *swift_files,
    ]
    lint = run(docker, check=False)
    raw = (lint.stdout or "").strip()
    if not raw:
        if lint.returncode not in (0, 2):
            print(lint.stderr or "SwiftLint failed with no output", file=sys.stderr)
            return lint.returncode
        print("SwiftLint reported no violations on the changed files.")
        return 0

    start = raw.find("[")
    end = raw.rfind("]")
    if start < 0 or end < start:
        print(raw)
        print(lint.stderr, file=sys.stderr)
        return 1

    violations = json.loads(raw[start : end + 1])
    filtered = []
    for item in violations:
        file_path = repo_relative(item.get("file", ""), workspace)
        line = int(item.get("line") or 0)
        if line in added_lines.get(file_path, set()):
            filtered.append((file_path, item))

    if not filtered:
        print("No SwiftLint issues on newly added/changed lines.")
        return 0

    print(f"Found {len(filtered)} SwiftLint issue(s) on new code:")
    for file_path, item in filtered:
        severity = (item.get("severity") or "Warning").lower()
        level = "error" if severity == "error" else "warning"
        rule = item.get("rule_id") or item.get("rule") or "swiftlint"
        reason = item.get("reason") or "SwiftLint violation"
        col = int(item.get("character") or 1)
        github_message(level, file_path, int(item.get("line") or 1), col, f"{reason} ({rule})")

    return 1


if __name__ == "__main__":
    sys.exit(main())
