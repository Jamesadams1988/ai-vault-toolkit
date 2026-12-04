#!/usr/bin/env python3
"""Report Cua seat and transport readiness without driving the desktop."""

import json
import subprocess
import sys


def main():
    try:
        result = subprocess.run(
            ["hyprctl", "-j", "cua:status"],
            capture_output=True, text=True, check=True, timeout=5,
        )
        status = json.loads(result.stdout)
        input_status = status.get("input", {})
        lanes = input_status.get("lanes", [])
        report = {
            "state": status["state"],
            "configured": status.get("configured"),
            "abi_matches": status.get("abi", {}).get("match"),
            "input_transport_ready": input_status.get("transport_ready"),
            "reported_seats": len(lanes),
            "active_leases": sum(bool(lane.get("lease_active")) for lane in lanes),
            "seats": [
                {key: lane.get(key) for key in ("lane", "lease_active", "seat_resources")}
                for lane in lanes
            ],
        }
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError) as error:
        print(f"Unable to read Cua status: {error}", file=sys.stderr)
        return 1
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
