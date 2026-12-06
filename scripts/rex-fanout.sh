#!/usr/bin/env bash
# Send one prompt to every idle agent in Rex.
#
# Dry run by default: it prints the targets and sends nothing. Add --send to
# actually submit. Working and blocked agents are skipped, because text sent to
# a blocked agent lands in its dialog and text sent to a working one lands
# mid-turn. Your own pane is always skipped, and so is any pane whose status
# came from a program that is no longer running: it is likely a bare shell.
#
# Usage: rex-fanout.sh [options] "the prompt text"

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SEND=0
WAIT=0
TIMEOUT=0
MATCH=""
APP="claude-code"
PROMPT=""

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

Options:
  --send             Actually submit. Without it, this is a dry run
  --wait             Wait for each agent to settle before moving to the next
  --timeout SECONDS  Per-agent timeout, requires --wait
  --match SUBSTRING  Only agents whose cwd contains this
  --app NAME         Status app to target (default: claude-code; "" for any)
  -h, --help         This text

Examples:
  rex-fanout.sh "git status, one line summary"
  rex-fanout.sh --send --match /code/myapp "what is left on this branch?"
  rex-fanout.sh --send --wait --timeout 120 "run the tests and report"

Exit status:
  0  completed, or dry run printed
  1  rex unreachable, a dependency missing, or one or more prompts failed
  2  bad arguments
EOF
}

die() { printf 'rex-fanout: %s\n' "$1" >&2; exit "${2:-1}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --send)    SEND=1; shift ;;
    --wait)    WAIT=1; shift ;;
    --timeout) [ $# -ge 2 ] || die "--timeout needs a value" 2
               TIMEOUT="$2"; shift 2 ;;
    --match)   [ $# -ge 2 ] || die "--match needs a value" 2
               MATCH="$2"; shift 2 ;;
    --app)     [ $# -ge 2 ] || die "--app needs a value" 2
               APP="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*)        die "unknown option: $1" 2 ;;
    *)         [ -z "$PROMPT" ] || die "give exactly one prompt (quote it)" 2
               PROMPT="$1"; shift ;;
  esac
done

[ -n "$PROMPT" ] || { usage >&2; exit 2; }
case "$TIMEOUT" in ''|*[!0-9]*) die "--timeout must be whole seconds, got: $TIMEOUT" 2 ;; esac
[ "$TIMEOUT" -eq 0 ] || [ "$WAIT" -eq 1 ] || die "--timeout requires --wait" 2

set -- --tsv
[ -z "$APP" ] || set -- "$@" --app "$APP"
listing="$("$SCRIPT_DIR/rex-agents.sh" "$@")" || exit 1

# Prints: session_id<TAB>block_id<TAB>cwd
targets="$(
  printf '%s\n' "$listing" \
    | awk -F'\t' -v m="$MATCH" -v me="${REX_BLOCK:-}" '
        ($5 == "idle" || $5 == "done") && $11 != "no" && $3 != me && (m == "" || index($9, m) > 0) {
          print $1 "\t" $3 "\t" $9 }'
)"

if [ -z "$targets" ]; then
  # shellcheck disable=SC2016  # the quotes are literal; $MATCH does expand here
  printf 'no idle agents%s\n' "${MATCH:+ matching '$MATCH'}"
  exit 0
fi

count=$(printf '%s\n' "$targets" | wc -l | tr -d ' ')

if [ "$SEND" -eq 0 ]; then
  printf 'dry run, would prompt %s agent(s):\n\n' "$count"
  printf '%s\n' "$targets" | while IFS=$'\t' read -r _ bid cwd; do
    printf '  %-6s  %s\n' "${bid: -6}" "${cwd/#"$HOME"/\~}"
  done
  printf '\nprompt: %s\n\nadd --send to submit\n' "$PROMPT"
  exit 0
fi

failed=0
printf 'prompting %s agent(s)\n' "$count"
while IFS=$'\t' read -r sid bid cwd; do
  [ -n "${bid:-}" ] || continue
  printf '  %-6s  %s ... ' "${bid: -6}" "${cwd/#"$HOME"/\~}"
  if [ "$WAIT" -eq 1 ]; then
    set -- -s "$sid" "$bid" "$PROMPT"
    [ "$TIMEOUT" -eq 0 ] || set -- --timeout "$TIMEOUT" "$@"
    # Exit 3 (blocked) still means the prompt was delivered.
    rc=0; out="$("$SCRIPT_DIR/rex-agent-wait.sh" "$@" 2>&1)" || rc=$?
    case "$rc" in
      0|3) printf '%s\n' "${out#* }" ;;
      *)   failed=$((failed + 1)); printf 'FAILED\n    %s\n' "$(printf '%s' "$out" | head -2)" ;;
    esac
  elif err="$( { rex send -s "$sid" -b "$bid" "$PROMPT" \
                 && rex send-key -s "$sid" -b "$bid" enter; } 2>&1)"; then
    printf 'sent\n'
  else
    failed=$((failed + 1))
    printf 'FAILED\n    %s\n' "$(printf '%s' "$err" | head -2)"
  fi
done <<EOF
$targets
EOF

# A failure may still have delivered the prompt. Capture the pane before retrying.
[ "$failed" -eq 0 ] || die "$failed of $count prompt(s) failed"
printf 'done\n'
