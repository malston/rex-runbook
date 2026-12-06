#!/usr/bin/env bash
# Optionally send a prompt to an agent's Rex terminal, then wait until it settles.
#
# Rex has no "agent prompt --wait". `rex wait` returns only when a process exits,
# and an agent never exits between turns. This polls the terminal's OSC 7501
# program status instead, and returns once it is idle, done, blocked, or error.
#
# Usage: rex-agent-wait.sh [options] BLOCK [PROMPT]

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SESSION=""
TIMEOUT=0
INTERVAL=0.5
TARGET=""
PROMPT=""
HAVE_PROMPT=0

usage() {
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

BLOCK is a full block ID or its last six characters, as rex-agents.sh prints.
With PROMPT, the text is typed and Return pressed, and the wait starts from
the next status report. PROMPT is refused for a pane with no status.
Without PROMPT, it waits for the current turn to end, or for a newly started
agent's first report. Pass --timeout for a pane that may never report.

Options:
  -s, --session ID   The block's session. Found automatically when omitted
  --timeout SECONDS  Give up after SECONDS (default: wait forever)
  --interval SECONDS Poll interval (default: 0.5)
  -h, --help         This text

Prints one line when it returns: BLOCK STATE[/KIND] MSG

Exit status:
  0  settled: idle or done
  1  timed out, rex unreachable, the block is gone, the pane has no status,
     or the program that reported it is no longer running (stale)
  2  bad arguments, or the target is your own pane
  3  blocked: the agent needs an answer (see rex capture)
  4  error: the program reported that it failed
  5  not sent: the agent was working or blocked, so the prompt was refused
EOF
}

die() { printf 'rex-agent-wait: %s\n' "$1" >&2; exit "${2:-1}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    -s|--session) [ $# -ge 2 ] || die "$1 needs a value" 2
                  SESSION="$2"; shift 2 ;;
    --timeout)    [ $# -ge 2 ] || die "--timeout needs a value" 2
                  TIMEOUT="$2"; shift 2 ;;
    --interval)   [ $# -ge 2 ] || die "--interval needs a value" 2
                  INTERVAL="$2"; shift 2 ;;
    -h|--help)    usage; exit 0 ;;
    -*)           die "unknown option: $1" 2 ;;
    *)            if [ -z "$TARGET" ]; then TARGET="$1"
                  elif [ "$HAVE_PROMPT" -eq 0 ]; then PROMPT="$1"; HAVE_PROMPT=1
                  else die "give one BLOCK and at most one PROMPT (quote it)" 2
                  fi
                  shift ;;
  esac
done

[ -n "$TARGET" ] || { usage >&2; exit 2; }
case "$TIMEOUT" in ''|*[!0-9]*) die "--timeout must be whole seconds, got: $TIMEOUT" 2 ;; esac

command -v rex >/dev/null || die "rex not found in PATH"
command -v jq  >/dev/null || die "jq not found in PATH"

# Resolve the target to a full block ID and its session.
if [ -z "$SESSION" ]; then
  matches="$("$SCRIPT_DIR/rex-agents.sh" --tsv --all \
    | awk -F'\t' -v t="$TARGET" 'substr($3, length($3) - length(t) + 1) == t { print $1 "\t" $3 }')"
  n=$(printf '%s' "$matches" | grep -c . || true)
  [ "$n" -eq 1 ] || die "BLOCK '$TARGET' matched $n terminals; pass a longer ID or -s SESSION"
  SESSION="${matches%%$'\t'*}"
  BLOCK="${matches#*$'\t'}"
else
  BLOCK="$TARGET"
fi

# Typing into your own pane types into the agent running this script.
case "${REX_BLOCK:-}" in
  "") ;;
  *"$BLOCK"|"$BLOCK") die "refusing to target your own pane ($REX_BLOCK)" 2 ;;
esac

ROOT_RECORD_JQ="$(cat "$SCRIPT_DIR/lib/root-record.jq")"

# Prints: state, kind, updated_at, msg, alive for the root record, separated by
# the unit separator (\037). Tabs would not do: bash `read` merges consecutive
# tabs, so an empty msg would shift the fields after it.
# state is "stale" when an idle, working or blocked record's program is gone.
# alive is yes, no, or "-" (unknown). See scripts/lib/root-record.jq.
status() {
  local st pr
  st="$(rex block call -s "$SESSION" -b "$BLOCK" program_status 2>/dev/null)" || return 1
  # Without process data, liveness is unknown rather than false.
  pr="$(rex block call -s "$SESSION" -b "$BLOCK" process 2>/dev/null)" || pr='{}'
  jq -rn --argjson st "$st" --argjson pr "$pr" "$ROOT_RECORD_JQ"'
    root_record($st; $pr) // {}
    | [(.state // "-"), (.kind // "-"), (.updated_at // ""), (.msg // ""),
       ({"true": "yes", "false": "no"}[(.alive | tostring)] // "-")] | join("\u001f")'
}

# The two reads in status() are not atomic, so a program that exits between
# them looks dead for one read. Only trust "dead" when a second read agrees.
owner_gone() {
  local again
  sleep "$INTERVAL"
  again="$(status)" || return 0
  [ "$(printf '%s' "$again" | cut -d $'\037' -f5)" = "no" ]
}

now="$(status)" || die "cannot read block $BLOCK in session $SESSION"
IFS=$'\037' read -r state _ baseline _ alive <<<"$now"

if [ "$HAVE_PROMPT" -eq 1 ]; then
  # A pane with no status, or whose reporter is gone, may be a plain shell.
  # Typing a prompt there runs it as a command.
  [ "$state" != "-" ] || die "block $BLOCK has reported no program status; is an agent running there?"
  if [ "$alive" = "no" ] && owner_gone; then
    die "block $BLOCK has a status from a program that is no longer running; not sent"
  fi
  case "$state" in
    working|blocked)
      printf 'rex-agent-wait: not sent, %s is %s\n' "${BLOCK: -6}" "$state" >&2
      exit 5 ;;
  esac
  rex send -s "$SESSION" -b "$BLOCK" "$PROMPT" || die "rex send failed"
  rex send-key -s "$SESSION" -b "$BLOCK" enter || die "rex send-key failed; the text may be typed but not submitted"
else
  # Without a prompt, a settled agent is already the answer.
  baseline=""
fi

start=$SECONDS
while true; do
  now="$(status)" || die "block $BLOCK is gone"
  IFS=$'\037' read -r state kind updated msg _ <<<"$now"
  # The agent crashed or was killed, so nothing will report again.
  if [ "$state" = "stale" ] && owner_gone; then
    die "the program in $BLOCK stopped running without clearing its status"
  fi
  # The first read after a send can still be the old idle report. Only a
  # newer report counts.
  if [ "$updated" != "$baseline" ]; then
    case "$state" in
      idle|done|blocked|error)
        label="$state"; [ "$kind" = "-" ] || label="$state/$kind"
        printf '%s %s %s\n' "${BLOCK: -6}" "$label" "$msg"
        case "$state" in
          blocked) exit 3 ;;
          error)   exit 4 ;;
          *)       exit 0 ;;
        esac ;;
    esac
  fi
  if [ "$TIMEOUT" -gt 0 ] && [ $((SECONDS - start)) -ge "$TIMEOUT" ]; then
    # A timeout does not mean the prompt was lost. Capture before retrying.
    die "timed out after ${TIMEOUT}s, last state $state"
  fi
  sleep "$INTERVAL"
done
