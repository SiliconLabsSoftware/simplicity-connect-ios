#!/usr/bin/env python3
"""Generate a browser-openable HTML unit-test report from an .xcresult bundle.

Uses `xcrun xcresulttool get test-results` (Xcode 16+) so the artifact can be
opened without Xcode, similar to Android Gradle HTML reports.
"""

from __future__ import annotations

import argparse
import html
import json
import subprocess
import sys
from pathlib import Path
from typing import Any


LEAF_NODE_TYPES = frozenset({"Test Case", "Test Case Run"})


def run_xcresulttool(subcommand: list[str], path: Path) -> dict[str, Any]:
    cmd = [
        "xcrun",
        "xcresulttool",
        "get",
        "test-results",
        *subcommand,
        "--path",
        str(path),
        "--compact",
    ]
    proc = subprocess.run(cmd, check=True, capture_output=True, text=True)
    return json.loads(proc.stdout)


def flatten_tests(
    nodes: list[dict[str, Any]],
    suite_path: list[str] | None = None,
) -> list[dict[str, str]]:
    suite_path = suite_path or []
    rows: list[dict[str, str]] = []

    for node in nodes:
        node_type = node.get("nodeType", "")
        name = node.get("name", "")
        children = node.get("children") or []

        if node_type in LEAF_NODE_TYPES and not children:
            rows.append(
                {
                    "suite": " / ".join(suite_path) if suite_path else "(root)",
                    "name": name,
                    "result": node.get("result") or "unknown",
                    "duration": node.get("duration") or "",
                    "details": node.get("details") or "",
                }
            )
            continue

        next_suite = suite_path
        if node_type in {"Test Suite", "Unit test bundle", "UI test bundle", "Test Plan"}:
            next_suite = suite_path + [name]
        elif node_type == "Test Case" and children:
            # Quick/Nimble nests example nodes under a Test Case; keep this name in the path.
            next_suite = suite_path + [name]

        if children:
            rows.extend(flatten_tests(children, next_suite))
        elif node_type == "Test Case":
            rows.append(
                {
                    "suite": " / ".join(suite_path) if suite_path else "(root)",
                    "name": name,
                    "result": node.get("result") or "unknown",
                    "duration": node.get("duration") or "",
                    "details": node.get("details") or "",
                }
            )

    return rows


def result_class(result: str) -> str:
    lowered = result.lower()
    if lowered == "passed":
        return "success"
    if lowered == "failed":
        return "failures"
    if lowered == "skipped":
        return "skipped"
    return "unknown"


def format_duration(summary: dict[str, Any]) -> str:
    start = summary.get("startTime")
    finish = summary.get("finishTime")
    if isinstance(start, (int, float)) and isinstance(finish, (int, float)) and finish >= start:
        return f"{finish - start:.3f}s"
    return "—"


def render_html(summary: dict[str, Any], rows: list[dict[str, str]]) -> str:
    total = int(summary.get("totalTestCount") or len(rows))
    passed = int(summary.get("passedTests") or 0)
    failed = int(summary.get("failedTests") or 0)
    skipped = int(summary.get("skippedTests") or 0)
    success_rate = f"{(100.0 * passed / total):.0f}%" if total else "—"
    overall = summary.get("result") or ("Failed" if failed else "Passed")
    title = summary.get("title") or "BlueGeckoTests"
    environment = summary.get("environmentDescription") or ""
    duration = format_duration(summary)

    failure_rows = [
        f"<tr><td>{html.escape(f.get('testName') or '')}</td>"
        f"<td>{html.escape(f.get('failureText') or '')}</td></tr>"
        for f in (summary.get("testFailures") or [])
    ]

    test_rows = []
    for row in rows:
        css = result_class(row["result"])
        details = html.escape(row["details"])
        test_rows.append(
            "<tr>"
            f"<td>{html.escape(row['suite'])}</td>"
            f"<td>{html.escape(row['name'])}</td>"
            f"<td class=\"{css}\">{html.escape(row['result'])}</td>"
            f"<td>{html.escape(row['duration'])}</td>"
            f"<td><pre>{details}</pre></td>"
            "</tr>"
        )

    failures_section = ""
    if failure_rows:
        failures_section = f"""
        <h2>Failures</h2>
        <table>
          <thead><tr><th>Test</th><th>Message</th></tr></thead>
          <tbody>
            {''.join(failure_rows)}
          </tbody>
        </table>
        """

    return f"""<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width, initial-scale=1"/>
<title>Test results - {html.escape(title)}</title>
<style>
  body {{ font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; margin: 24px; color: #222; }}
  h1, h2 {{ margin-bottom: 8px; }}
  .summary {{ display: flex; gap: 16px; flex-wrap: wrap; margin: 16px 0 24px; }}
  .infoBox {{ min-width: 110px; padding: 12px 16px; border: 1px solid #ddd; border-radius: 8px; background: #fafafa; text-align: center; }}
  .infoBox .counter, .infoBox .percent {{ font-size: 28px; font-weight: 700; }}
  .infoBox p {{ margin: 4px 0 0; color: #666; }}
  .successRate {{ background: #e8f7ea; border-color: #b7e0bd; }}
  .failedRate {{ background: #fdecec; border-color: #f0b4b4; }}
  table {{ border-collapse: collapse; width: 100%; margin-top: 12px; }}
  th, td {{ border: 1px solid #ddd; padding: 8px 10px; text-align: left; vertical-align: top; }}
  th {{ background: #f3f3f3; }}
  tr:nth-child(even) {{ background: #fafafa; }}
  td.success {{ color: #1b7f2a; font-weight: 600; }}
  td.failures {{ color: #b00020; font-weight: 600; }}
  td.skipped {{ color: #8a6d00; font-weight: 600; }}
  pre {{ margin: 0; white-space: pre-wrap; font-family: ui-monospace, Menlo, monospace; font-size: 12px; }}
  .meta {{ color: #666; margin-bottom: 16px; }}
</style>
</head>
<body>
<div id="content">
  <h1>All Results</h1>
  <p class="meta"><strong>{html.escape(title)}</strong><br/>{html.escape(environment)}</p>
  <div class="summary">
    <div class="infoBox"><div class="counter">{total}</div><p>tests</p></div>
    <div class="infoBox"><div class="counter">{failed}</div><p>failures</p></div>
    <div class="infoBox"><div class="counter">{skipped}</div><p>skipped</p></div>
    <div class="infoBox duration"><div class="counter">{html.escape(duration)}</div><p>duration</p></div>
    <div class="infoBox {"failedRate" if failed else "successRate"}">
      <div class="percent">{html.escape(success_rate)}</div>
      <p>{html.escape(str(overall))}</p>
    </div>
  </div>
  {failures_section}
  <h2>Tests</h2>
  <table class="test-results">
    <thead>
      <tr>
        <th>Suite</th>
        <th>Name</th>
        <th>Result</th>
        <th>Duration</th>
        <th>Details</th>
      </tr>
    </thead>
    <tbody>
      {''.join(test_rows) if test_rows else '<tr><td colspan="5">No test cases found in result bundle.</td></tr>'}
    </tbody>
  </table>
</div>
</body>
</html>
"""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--xcresult",
        type=Path,
        default=Path("TestResults.xcresult"),
        help="Path to the .xcresult bundle",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("reports/tests/index.html"),
        help="HTML report output path",
    )
    args = parser.parse_args()

    if not args.xcresult.exists():
        print(f"error: xcresult not found: {args.xcresult}", file=sys.stderr)
        return 1

    try:
        summary = run_xcresulttool(["summary"], args.xcresult)
        tests = run_xcresulttool(["tests"], args.xcresult)
    except (subprocess.CalledProcessError, json.JSONDecodeError) as exc:
        print(f"error: failed to read xcresult: {exc}", file=sys.stderr)
        if isinstance(exc, subprocess.CalledProcessError) and exc.stderr:
            print(exc.stderr, file=sys.stderr)
        return 1

    rows = flatten_tests(tests.get("testNodes") or [])
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(render_html(summary, rows), encoding="utf-8")
    print(f"Wrote HTML report: {args.output} ({len(rows)} test rows)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
