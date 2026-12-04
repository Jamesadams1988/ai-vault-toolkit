#!/usr/bin/env bash
# From an experiment directory, serialize control/candidate runs on one device.
# Usage: bash scripts/queue.sh control candidate control
set -euo pipefail
if (( $# == 0 )); then
  echo 'Pass one or more configuration names from configs/.' >&2
  exit 2
fi
lock=${QUEUE_LOCK:-${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/inference-hillclimb-${UID}.lock}
exec 9>"$lock"
flock 9
read -ra flags <<< "${BENCH_FLAGS:-}"
for name in "$@"; do
  [[ $name =~ ^[[:alnum:]_-]+$ ]] || { echo 'Invalid configuration name.' >&2; exit 2; }
  log=$(mktemp "runs-${name}-XXXXXX.log")
  if python3 "${BENCH:-$(dirname "$0")/bench.py}" run "configs/$name.json" "${flags[@]}" >"$log" 2>&1; then
    echo "Completed $name ($log)"
  else
    echo "Failed $name ($log)" >&2
    exit 1
  fi
done
