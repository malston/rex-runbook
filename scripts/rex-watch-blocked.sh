#!/usr/bin/env bash
# Poll every Rex terminal and raise a notification when one becomes blocked.
#
# A blocked agent is showing an approval or question dialog and has stopped
# until someone answers it. It reports this as OSC 7501 program status, which
# Claude Code does. Run this in a spare pane and stop checking the others.
#
# Usage: rex-watch-blocked.sh [--interval SECONDS] [--once] [--quiet]

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INTERVAL=10
ONCE=0
QUIET=0

usage() {
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

Options:
  --interval SECONDS   Seconds between polls (default: 10)
  --once               Report the current blocked set and exit
  --quiet              Do not print the per-poll heartbeat
  -h, --help           This text

Notifications use macOS `osascript`. Elsewhere, only the printed line appears.

Exit status:
  0  clean exit, or --once completed
  1  rex is not reachable, or a dependency is missing
  2  bad arguments
EOF
}

die() { printf 'rex-watch-blocked: %s\n' "$1" >&2; exit "${2:-1}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --interval) [ $# -ge 2 ] || die "--interval needs a value" 2
                INTERVAL="$2"; shift 2 ;;
    --once)     ONCE=1; shift ;;
    --quiet)    QUIET=1; shift ;;
    -h|--help)  usage; exit 0 ;;
    *)          die "unknown argument: $1" 2 ;;
  esac
done

case "$INTERVAL" in
  ''|*[!0-9]*) die "--interval must be a whole number of seconds, got: $INTERVAL" 2 ;;
esac
[ "$INTERVAL" -ge 1 ] || die "--interval must be at least 1" 2

command -v rex >/dev/null || die "rex not found in PATH"
command -v jq  >/dev/null || die "jq not found in PATH"
rex --autostart=false ls >/dev/null 2>&1 || die "cannot reach the rex server (rex server status)"

# Prints: block_id, session_label, kind, cwd, msg, separated by the unit
# separator (\037) so an empty session label cannot shift the fields in `read`.
blocked_now() {
  "$SCRIPT_DIR/rex-agents.sh" --tsv \
    | awk -F'\t' -v OFS='\037' '$5 == "blocked" { print $3, $2, $6, $9, $10 }'
}

notify() {
  command -v osascript >/dev/null || return 0
  # Pass text as arguments so quotes in an agent's message cannot break the script.
  osascript -e 'on run argv' \
            -e 'display notification (item 2 of argv) with title (item 1 of argv) sound name "Glass"' \
            -e 'end run' "$1" "$2" >/dev/null 2>&1 \
    || printf '  (notification failed; the agent is still blocked)\n' >&2
}

notified=" "

# Each poll scans the fleet once; poll and reap share the result. A scan costs
# two `rex block call` round trips per pane, about 4.6s for 28 panes.
blocked=""

poll() {
  local found=0 bid slabel kind cwd msg short
  blocked="$(blocked_now)"
  while IFS=$'\037' read -r bid slabel kind cwd msg; do
    [ -n "${bid:-}" ] || continue
    found=1
    case "$notified" in
      *" $bid "*) continue ;;
    esac
    notified="$notified$bid "
    short="${bid: -6}"
    printf '%s  BLOCKED  %s  %s  %s  %s\n' "$(date '+%H:%M:%S')" "$short" "$slabel" "$kind" "${msg:0:80}"
    notify "Agent blocked: $slabel $short" "${msg:-needs an answer} (${cwd/#"$HOME"/\~})"
  done <<EOF
$blocked
EOF
  return $(( found == 0 ))
}

# A terminal that stops being blocked becomes eligible to notify again.
reap() {
  local still kept bid
  still=" $(printf '%s\n' "$blocked" | cut -d $'\037' -f1 | tr '\n' ' ') "
  kept=" "
  for bid in $notified; do
    case "$still" in
      *" $bid "*) kept="$kept$bid " ;;
    esac
  done
  notified="$kept"
}

if [ "$ONCE" -eq 1 ]; then
  if poll; then :; else printf 'no agents are blocked\n'; fi
  exit 0
fi

printf 'watching every %ss, ctrl+c to stop\n' "$INTERVAL"
while true; do
  poll || { [ "$QUIET" -eq 1 ] || printf '%s  all clear\n' "$(date '+%H:%M:%S')"; }
  reap
  sleep "$INTERVAL"
done
