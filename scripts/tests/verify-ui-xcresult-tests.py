#!/usr/bin/env python3
"""Offline unit tests for scripts/ci/verify-ui-xcresult.py."""

from __future__ import annotations

import json
import pathlib
import subprocess
import sys

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "ci" / "verify-ui-xcresult.py"


def run_verifier(payload: dict, mode: str, expected: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        [sys.executable, str(SCRIPT), mode, *expected],
        input=json.dumps(payload),
        text=True,
        capture_output=True,
        check=False,
    )


def make_bundle(cases: list[dict]) -> dict:
    return {
        "testNodes": [
            {
                "nodeType": "Test Plan",
                "name": "Hackers",
                "children": [
                    {
                        "nodeType": "UI test bundle",
                        "name": "HackersUITests",
                        "children": cases,
                    }
                ],
            }
        ]
    }


def main() -> int:
    # 1. Clean pass
    res = run_verifier(
        make_bundle([
            {"nodeType": "Test Case", "name": "testA()", "nodeIdentifier": "Suite/testA()", "result": "Passed"},
        ]),
        "single",
        ["Suite/testA()"],
    )
    assert res.returncode == 0, res.stderr
    assert "::warning::" not in res.stdout

    # 2. Failed-then-passed retry emits flaky warning and succeeds
    res = run_verifier(
        make_bundle([
            {
                "nodeType": "Test Case",
                "name": "testFlaky()",
                "nodeIdentifier": "Suite/testFlaky()",
                "result": "Passed",
                "children": [
                    {"nodeType": "Repetition", "name": "Run 1", "result": "Failed"},
                    {"nodeType": "Repetition", "name": "Run 2", "result": "Passed"},
                ],
            }
        ]),
        "shard1",
        ["Suite/testFlaky()"],
    )
    assert res.returncode == 0, res.stderr
    assert "::warning::Flaky UI test passed on retry: Suite/testFlaky()" in res.stdout

    # 3. Twice-failed fails cleanly
    res = run_verifier(
        make_bundle([
            {
                "nodeType": "Test Case",
                "name": "testBroken()",
                "nodeIdentifier": "Suite/testBroken()",
                "result": "Failed",
                "children": [
                    {"nodeType": "Repetition", "name": "Run 1", "result": "Failed"},
                    {"nodeType": "Repetition", "name": "Run 2", "result": "Failed"},
                ],
            }
        ]),
        "shard1",
        ["Suite/testBroken()"],
    )
    assert res.returncode != 0
    assert "Suite/testBroken() (Failed)" in res.stderr

    # 4. Skipped test fails cleanly
    res = run_verifier(
        make_bundle([
            {"nodeType": "Test Case", "name": "testSkip()", "nodeIdentifier": "Suite/testSkip()", "result": "Skipped"},
        ]),
        "shard1",
        ["Suite/testSkip()"],
    )
    assert res.returncode != 0
    assert "Suite/testSkip() (Skipped)" in res.stderr

    # 5. Flaky pass alongside permanent failure still emits warning and fails
    res = run_verifier(
        make_bundle([
            {
                "nodeType": "Test Case",
                "name": "testFlaky()",
                "nodeIdentifier": "Suite/testFlaky()",
                "result": "Passed",
                "children": [
                    {"nodeType": "Repetition", "name": "Run 1", "result": "Failed"},
                    {"nodeType": "Repetition", "name": "Run 2", "result": "Passed"},
                ],
            },
            {
                "nodeType": "Test Case",
                "name": "testBroken()",
                "nodeIdentifier": "Suite/testBroken()",
                "result": "Failed",
            },
        ]),
        "shard1",
        ["Suite/testFlaky()", "Suite/testBroken()"],
    )
    assert res.returncode != 0
    assert "::warning::Flaky UI test passed on retry: Suite/testFlaky()" in res.stdout
    assert "Suite/testBroken() (Failed)" in res.stderr

    # 6. Missing expected test fails
    res = run_verifier(
        make_bundle([
            {"nodeType": "Test Case", "name": "testA()", "nodeIdentifier": "Suite/testA()", "result": "Passed"},
        ]),
        "shard1",
        ["Suite/testA()", "Suite/testB()"],
    )
    assert res.returncode != 0
    assert "Missing: ['Suite/testB()']" in res.stderr

    print("All verify-ui-xcresult.py tests passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
