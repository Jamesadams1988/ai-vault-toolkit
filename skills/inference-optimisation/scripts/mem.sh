#!/usr/bin/env bash
# Print container anonymous memory plus GPU residency in bytes (Linux cgroup v2).
# Usage: bash mem.sh CONTAINER [unified]
set -euo pipefail
container=${1:?container name required}
mode=${2:-auto}
init_pid=$(docker inspect -f '{{.State.Pid}}' "$container")
[[ $init_pid =~ ^[1-9][0-9]*$ ]] || { echo "Container is not running." >&2; exit 1; }
cgroup_path=$(awk -F: '$1 == "0" {print $3}' "/proc/$init_pid/cgroup")
[[ $cgroup_path = /* ]] || { echo "cgroup v2 is required." >&2; exit 1; }
anon=$(awk '$1 == "anon" {print $2}' "/sys/fs/cgroup$cgroup_path/memory.stat")
[[ $anon =~ ^[0-9]+$ ]] || { echo "Cannot read container anonymous memory." >&2; exit 1; }
pid_list=$(docker top "$container" -eo pid | awk 'NR > 1 {print $1}')
[[ -n $pid_list ]] || { echo "Container has no observable processes." >&2; exit 1; }
mapfile -t pids <<< "$pid_list"
gpu=0

if [[ $mode != unified ]] && command -v nvidia-smi >/dev/null; then
  usage=$(nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader,nounits)
  for pid in "${pids[@]}"; do
    mib=$(awk -F, -v pid="$pid" '$1+0 == pid {gsub(/[[:space:]]/, "", $2); if ($2 !~ /^[0-9]+$/) exit 1; sum += $2} END {print sum+0}' <<< "$usage")
    gpu=$((gpu + mib * 1048576))
  done
else
  # Deduplicate file descriptors that refer to the same DRM client/device.
  declare -A seen
  for pid in "${pids[@]}"; do
    [[ -d /proc/$pid ]] || continue
    descriptor_dir=/proc/$pid/fdinfo
    [[ -r $descriptor_dir && -x $descriptor_dir ]] || { echo "Cannot read GPU file descriptors." >&2; exit 1; }
    for fd in "$descriptor_dir"/*; do
      [[ -e $fd ]] || continue
      # Read once. An fd can disappear between directory listing and read.
      if ! sample=$(cat "$fd" 2>/dev/null); then
        [[ ! -e $fd ]] && continue
        echo "Cannot read GPU file descriptor." >&2
        exit 1
      fi
      client=$(awk '$1 == "drm-client-id:" {print $2}' <<< "$sample")
      [[ -n $client ]] || continue
      device=$(awk '$1 == "drm-pdev:" {print $2}' <<< "$sample")
      key=$device/$client
      [[ ! -v "seen[$key]" ]] || continue
      kib=$(awk '/^drm-resident-/ {if ($3 != "KiB") exit 1; sum += $2; found=1} END {if (!found) exit 1; print sum+0}' <<< "$sample") || { echo "Driver lacks readable KiB residency counters." >&2; exit 1; }
      seen[$key]=1
      gpu=$((gpu + kib * 1024))
    done
  done
fi
echo $((gpu + anon))
