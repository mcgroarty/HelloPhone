#!/usr/bin/env python3
"""Pick an available iOS Simulator destination for xcodebuild."""

from __future__ import annotations

import json
import subprocess
import sys


def runtime_version(runtime_id: str) -> tuple[int, ...]:
    marker = "SimRuntime.iOS-"
    if marker not in runtime_id:
        return (0,)
    raw = runtime_id.split(marker, 1)[1]
    parts = []
    for piece in raw.split("-"):
        try:
            parts.append(int(piece))
        except ValueError:
            break
    return tuple(parts) or (0,)


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in {"iPhone", "iPad"}:
        print("usage: pick_simulator.py iPhone|iPad", file=sys.stderr)
        return 2

    family = sys.argv[1]
    payload = json.loads(
        subprocess.check_output(
            ["xcrun", "simctl", "list", "devices", "available", "-j"],
            text=True,
        )
    )

    candidates: list[tuple[tuple[int, ...], str, str]] = []
    for runtime, devices in payload.get("devices", {}).items():
        if "iOS" not in runtime:
            continue
        version = runtime_version(runtime)
        for device in devices:
            name = device.get("name", "")
            udid = device.get("udid", "")
            if not device.get("isAvailable", False) or not udid:
                continue
            if family == "iPhone" and name.startswith("iPhone"):
                candidates.append((version, name, udid))
            elif family == "iPad" and name.startswith("iPad"):
                candidates.append((version, name, udid))

    if not candidates:
        print(f"No available {family} simulator found.", file=sys.stderr)
        return 1

    candidates.sort(key=lambda item: (item[0], item[1]), reverse=True)
    _version, name, udid = candidates[0]
    print(f"platform=iOS Simulator,id={udid}")
    print(f"Selected {family} simulator: {name} ({udid})", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
