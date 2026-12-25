#!/usr/bin/env python3
"""Verify an Xcode UI test result bundle against expected test identifiers.

Reads JSON from `xcrun xcresulttool get test-results tests --compact` on stdin.
Emits GitHub Actions warnings for tests that failed on an earlier attempt and
passed on retry, and fails on any non-passing, duplicate, missing, or unexpected
test case.
"""

from __future__ import annotations

import json
import sys


def collect_test_cases(node: object, cases: list[dict]) -> None:
    if isinstance(node, dict):
        if node.get("nodeType") == "Test Case":
            cases.append(node)
        for value in node.values():
            collect_test_cases(value, cases)
    elif isinstance(node, list):
        for value in node:
            collect_test_cases(value, cases)


def has_failed_attempt(node: object) -> bool:
    if isinstance(node, dict):
        if node.get("result") == "Failed":
            return True
        return any(has_failed_attempt(child) for child in node.get("children", []))
    if isinstance(node, list):
        return any(has_failed_attempt(item) for item in node)
    return False


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        raise SystemExit("Usage: verify-ui-xcresult.py <mode> <expected_id> [...]")

    mode = argv[1]
    expected = argv[2:]
    root = json.load(sys.stdin)
    cases: list[dict] = []
    collect_test_cases(root, cases)

    identifiers = [test.get("nodeIdentifier", test["name"]) for test in cases]
    failures = [
        f"{test.get('nodeIdentifier', test['name'])} ({test.get('result', 'Unknown')})"
        for test in cases
        if test.get("result") != "Passed"
    ]
    flaky = [
        test.get("nodeIdentifier", test["name"])
        for test in cases
        if test.get("result") == "Passed"
        and any(has_failed_attempt(child) for child in test.get("children", []))
    ]
    for name in flaky:
        print(f"::warning::Flaky UI test passed on retry: {name}")

    if failures:
        raise SystemExit(
            "UI test result bundle contains non-passing cases: {}".format(
                ", ".join(failures)
            )
        )

    if len(identifiers) != len(set(identifiers)):
        raise SystemExit(
            f"{mode.capitalize()} result contains duplicate test cases: {identifiers!r}"
        )
    if sorted(identifiers) != sorted(expected):
        missing = sorted(set(expected) - set(identifiers))
        unexpected = sorted(set(identifiers) - set(expected))
        raise SystemExit(
            f"{mode.capitalize()} result mismatch. Missing: {missing!r}; "
            f"unexpected: {unexpected!r}; got: {identifiers!r}"
        )

    if mode == "single":
        print(f"Verified {identifiers[0]} passed exactly once.")
    else:
        print(f"Verified {len(identifiers)} {mode} UI test case(s) in the result bundle.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
