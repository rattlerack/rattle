#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Runs a command, measured, until a deadline, under a memory guard.
#
#   measure.sh LOG_DIR DEADLINE -- COMMAND...
#
# DEADLINE is a Unix time. The command runs in the current folder, in a process group of its own,
# under /usr/bin/time -v, with its output in LOG_DIR/output.log. Every MEASURE_SAMPLE_SECONDS (default 15) it
# records the host's MemAvailable, the group's resident memory, the swap in use, the free disk of the
# current folder's file system, the size of MEASURE_WATCH (a folder, if set) and the last "Stage N" line of the
# output. It stops the group at DEADLINE, or when MemAvailable falls below MEASURE_MIN_AVAILABLE_KIB (default
# 512 MiB), so that the runner keeps the memory to report and upload what happened.
#
# LOG_DIR/result.txt names the outcome. The exit status is the command's; 124 if the deadline stopped
# it, 125 if the memory guard did.

set -euo pipefail
export LC_ALL=C

fail() { echo "error: $*" >&2; exit 2; }
[ $# -ge 4 ] && [ "$3" = -- ] || fail "usage: $0 LOG_DIR DEADLINE -- COMMAND..."
logs=$(realpath -m "$1") deadline=$2
shift 3
[[ $deadline =~ ^[0-9]+$ ]] || fail "DEADLINE is not a Unix time: $deadline"
min_available_kib=${MEASURE_MIN_AVAILABLE_KIB:-524288}
interval=${MEASURE_SAMPLE_SECONDS:-15}
watch=${MEASURE_WATCH:-}
mkdir -p "$logs"
[ -z "$(ls -A "$logs")" ] || fail "$logs is not empty"

meminfo() { awk -v key="$1:" '$1 == key { print $2 }' /proc/meminfo; }
disk_free_kib() { df -k --output=avail . | tail -n 1 | tr -d ' '; }

start=$(date +%s)
{
  echo "command $*"
  echo "started $(date -u -d "@$start" +%FT%TZ)"
  echo "deadline $(date -u -d "@$deadline" +%FT%TZ)"
  echo "host $(uname -srm); $(nproc --all) logical CPUs; $(meminfo MemTotal) KiB memory; $(meminfo SwapTotal) KiB swap"
  echo "cpu $(awk -F ': ' '/^model name/ { print $2; exit }' /proc/cpuinfo)"
  echo "disk_free_kib_before $(disk_free_kib)"
} > "$logs/result.txt"
echo "time available_kib group_rss_kib swap_used_kib disk_free_kib watch_kib stage" > "$logs/samples.txt"

setsid /usr/bin/time -v -o "$logs/time.txt" "$@" > "$logs/output.log" 2>&1 &
leader=$!
# The leader is /usr/bin/time; only that group, in this pid namespace, is ever signalled.
is_ours() {
  [ "$(readlink "/proc/$leader/ns/pid" 2> /dev/null)" = "$(readlink /proc/self/ns/pid)" ] &&
    [ "$(ps -o pgid= -p "$leader" 2> /dev/null | tr -d ' ')" = "$leader" ]
}
sleep 1
stop() {
  is_ours || return 0
  kill -TERM -- "-$leader" 2> /dev/null || true
  for _ in $(seq 30); do kill -0 "$leader" 2> /dev/null || return 0; sleep 1; done
  kill -KILL -- "-$leader" 2> /dev/null || true
}

stopped=no
while kill -0 "$leader" 2> /dev/null; do
  available=$(meminfo MemAvailable)
  swap=$(($(meminfo SwapTotal) - $(meminfo SwapFree)))
  rss=$( { ps -o rss= -g "$leader" 2> /dev/null || true; } | awk '{ s += $1 } END { print s + 0 }')
  size=unknown
  # Files come and go under du while the command runs, which makes it fail; its total still counts.
  [ -z "$watch" ] || size=$( { du -sk "$watch" 2> /dev/null || true; } | cut -f 1)
  stage=$(grep -a -o '^Stage [0-9]*' "$logs/output.log" 2> /dev/null | tail -n 1 | tr ' ' _ || true)
  echo "$(date -u +%FT%TZ) $available $rss $swap $(disk_free_kib) ${size:-unknown} ${stage:--}" >> "$logs/samples.txt"
  if ((available < min_available_kib)); then
    stopped="memory: MemAvailable $available KiB < $min_available_kib KiB"
    stop
    break
  fi
  if (($(date +%s) >= deadline)); then
    stopped="time: the deadline $(date -u -d "@$deadline" +%FT%TZ) came"
    stop
    break
  fi
  sleep "$interval"
done
while kill -0 "$leader" 2> /dev/null; do sleep 1; done
wait "$leader" 2> /dev/null || true
status=$(awk -F ': ' '/Exit status/ { print $2 }' "$logs/time.txt" 2> /dev/null || true)
end=$(date +%s)

{
  echo "ended $(date -u -d "@$end" +%FT%TZ)"
  echo "seconds $((end - start))"
  echo "exit_status ${status:-unknown}"
  echo "stopped_by $stopped"
  awk 'NR > 1 {
         if (low == "" || $2 < low) low = $2
         if ($3 > rss) rss = $3
         if ($4 > swap) swap = $4
         if (disk == "" || $5 < disk) disk = $5
         if ($6 != "unknown" && $6 > watch) watch = $6
         if ($7 != "-" && !($7 in seen)) { seen[$7]; print "reached_" $7, $1 }
       }
       END {
         print "lowest_available_kib", low; print "peak_group_rss_kib", rss + 0; print "peak_swap_used_kib", swap + 0
         print "lowest_disk_free_kib", disk; print "peak_watch_kib", watch + 0
       }' "$logs/samples.txt"
  awk -F ': ' '/Maximum resident set size/ { print "peak_process_rss_kib", $2 }' "$logs/time.txt" 2> /dev/null || true
  echo "disk_free_kib_after $(disk_free_kib)"
} >> "$logs/result.txt"

case $stopped in
  time:*) exit 124 ;;
  memory:*) exit 125 ;;
esac
[ "${status:-}" ] || exit 1
exit "$status"
