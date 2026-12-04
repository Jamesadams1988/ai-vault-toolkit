#!/usr/bin/env python3
"""Run Vault VRAM checks with the controller from this checkout or PATH."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    check = sub.add_parser("check")
    check.add_argument("model")
    check.add_argument("--profile", required=True)
    check.add_argument("--reuse", metavar="INSTANCE")
    watch = sub.add_parser("watch")
    watch.add_argument("--interval", type=float, default=2.0)
    watch.add_argument("--samples", type=int, default=0, help="Zero watches continuously.")
    args = parser.parse_args()

    checkout = Path(__file__).resolve().parents[3] / "vault" / "ai-vault"
    controller = str(checkout) if checkout.is_file() else shutil.which("ai-vault")
    if controller is None:
        parser.exit(2, "Install the ai-vault controller on PATH.\n")
    if args.action != "watch":
        os.execv(controller, [controller, *sys.argv[1:]])

    if not (0.05 <= args.interval <= 3600) or args.samples < 0:
        parser.error("Choose an interval of 0.05 to 3600 seconds and nonnegative samples.")
    if args.samples == 0:
        os.execv(controller, [controller, "watch", "--interval", str(args.interval)])
    for index in range(args.samples):
        result = subprocess.run([controller, "watch", "--once"])
        if result.returncode:
            return result.returncode
        if index + 1 < args.samples:
            time.sleep(args.interval)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
