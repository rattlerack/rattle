#!/bin/bash
# peak.sh: every five seconds, the memory in MB that the compiler's largest process has held at the most and all of them hold, which step that
# is, and how much swap is used. A process holds its compressed pages too, which `ps` leaves out.
while sleep 5; do
  total=0 most=0 step=
  for pid in $(pgrep -x rattle); do
    read -r held peak <<< "$(footprint -p "$pid" -f bytes 2> /dev/null | awk '/phys_footprint/ { printf "%d ", $2 / 1048576 }')"
    [ -n "$held" ] || held=$(($(ps -o rss= -p "$pid" || echo 0) / 1024))
    total=$((total + held))
    [ "${peak:-$held}" -le "$most" ] || { most=${peak:-$held}; step=$(ps -o args= -p "$pid" | cut -c 1-200 | grep -oE 'rattle [a-z-]+ --crate-name [^ ]+'); }
  done
  echo "$most $total $step $(sysctl -n vm.swapusage)"
done
