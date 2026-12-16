"""Check the app and local packages against Data's direct SwiftSoup dependency."""

import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FILES = [
    "Data/Package.resolved",
    "DesignSystem/Package.resolved",
    "Features/Package.resolved",
    "Shared/Package.resolved",
    "Hackers.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved",
]


def read_pin(name):
    path = ROOT / name
    if not path.is_file():
        raise SystemExit(f"{name} is missing. Resolve packages before checking pins.")
    document = json.loads(path.read_text())
    pins = [pin for pin in document["pins"] if pin["identity"] == "swiftsoup"]
    if len(pins) != 1 or pins[0]["location"] != "https://github.com/scinfu/SwiftSoup.git":
        raise SystemExit(f"{name} must contain one upstream SwiftSoup pin.")
    state = pins[0]["state"]
    if not state.get("version") or not state.get("revision"):
        raise SystemExit(f"{name} needs a SwiftSoup version and revision.")
    return path, document, state


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sync", action="store_true", help="Copy the reviewed Data pin to consumers")
    args = parser.parse_args()
    source, *consumers = [read_pin(name) for name in FILES]
    expected = source[2]
    mismatches = [(path, doc, state) for path, doc, state in consumers if state != expected]
    for path, document, state in mismatches:
        print(f"{path.relative_to(ROOT)}: {state['version']} ({state['revision']})")
        if args.sync:
            state.clear()
            state.update(expected)
            path.write_text(json.dumps(document, indent=2, separators=(",", " : "), ensure_ascii=False) + "\n")
    if mismatches and not args.sync:
        raise SystemExit(
            f"Data pins SwiftSoup {expected['version']} ({expected['revision']}). "
            "Review Data/Package.resolved, then run python3 scripts/ci/swiftsoup-pins.py --sync"
        )


if __name__ == "__main__":
    main()
