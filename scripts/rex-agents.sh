#!/usr/bin/env bash
# List every Rex terminal that has reported a program status, in every session.
#
# Rex has no "agent list" command. This walks every session and block, reads
# each terminal's OSC 7501 program status, and prints one line per terminal.
# Claude Code reports its status this way, so its panes show up here.
#
# Usage: rex-agents.sh [--tsv] [--all] [--app NAME]

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT_RECORD_JQ="$(cat "$SCRIPT_DIR/lib/root-record.jq")"
TSV=0
ALL=0
APP=""

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

Options:
  --tsv        Tab-separated output for scripts, no header
  --all        Include terminals that have reported no status (state "-")
  --app NAME   Only terminals whose status app is NAME, such as claude-code
  -h, --help   This text

TSV columns, in order:
  session_id  session_label  block_id  block_label  state  kind  app  program  cwd  msg  alive

state is idle, working, done, blocked, error, or "-" for no status. It is
"stale" when an idle, working or blocked record's program is no longer
running, such as an agent that crashed: the pane is likely a bare shell. done
and error keep their state after the program exits, as the protocol says.
kind is permission, question, or auth when blocked, otherwise "-". The status
comes from the root record, or the first record when there is no root record.

alive (the RUN column in the table) is yes when the program that reported the
status is still the pane's foreground process or one of its ancestors, no when
it is not, and "-" when Rex did not record one. Never type into a pane where
it is no. A program that exits between the two reads shows no for one listing.

Exit status:
  0  listed, even if nothing matched
  1  rex unreachable or a dependency missing
  2  bad arguments
EOF
}

die() { printf 'rex-agents: %s\n' "$1" >&2; exit "${2:-1}"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --tsv)     TSV=1; shift ;;
    --all)     ALL=1; shift ;;
    --app)     [ $# -ge 2 ] || die "--app needs a value" 2
               APP="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *)         die "unknown argument: $1" 2 ;;
  esac
done

command -v rex >/dev/null || die "rex not found in PATH"
command -v jq  >/dev/null || die "jq not found in PATH"

# --autostart=false: a listing should report a missing server, not start one.
sessions_json="$(rex --autostart=false ls --json 2>/dev/null)" \
  || die "cannot reach the rex server (rex server status)"

rows() {
  local sid slabel blocks bid blabel st pr
  while IFS=$'\t' read -r sid slabel; do
    [ -n "${sid:-}" ] || continue
    # `rex block ls -A --json` is refused, so list each session on its own.
    # A session can close between `rex ls` and here. Skip it.
    blocks="$(rex block ls -s "$sid" --json 2>/dev/null)" || continue
    printf '%s' "$blocks" \
      | jq -r '.blocks[] | select(.creator_name == "com.superlogical.terminal")
               | "\(.block_id)\t\(.label // "")"' \
      | while IFS=$'\t' read -r bid blabel; do
          [ -n "${bid:-}" ] || continue
          # A block can close between the listing and this call. Skip it.
          st="$(rex block call -s "$sid" -b "$bid" program_status 2>/dev/null)" || continue
          pr="$(rex block call -s "$sid" -b "$bid" process 2>/dev/null)" || pr='{}'
          jq -rn --argjson st "$st" --argjson pr "$pr" \
                 --arg sid "$sid" --arg slabel "$slabel" \
                 --arg bid "$bid" --arg blabel "$blabel" \
                 --argjson all "$ALL" --arg app "$APP" \
                 "$ROOT_RECORD_JQ"'
            root_record($st; $pr) as $r
            | if $r == null and $all == 0 then empty
              elif $app != "" and ($r.effective_app // "") != $app then empty
              else [ $sid, $slabel, $bid, $blabel,
                     ($r.state // "-"), ($r.kind // "-"), ($r.effective_app // "-"),
                     ($pr.foreground.argv0 // $pr.foreground.name // "-"),
                     ($pr.foreground.cwd // $pr.child.cwd // "-"),
                     ($r.msg // ""),
                     ({"true": "yes", "false": "no"}[($r.alive | tostring)] // "-") ] | @tsv
              end'
        done
  done <<EOF
$(printf '%s' "$sessions_json" | jq -r '.sessions[] | "\(.session_id)\t\(.label // "")"')
EOF
}

if [ "$TSV" -eq 1 ]; then
  rows
  exit 0
fi

# Rex accepts the end of an ID (at least four characters) as a target, scoped by -s.
printf '%-6s  %-20.20s  %-7s  %-3s  %-11s  %-40s  %s\n' BLOCK SESSION STATE RUN APP CWD MSG
# tr: bash `read` merges consecutive tabs, so empty fields would shift.
rows | tr '\t' '\037' | while IFS=$'\037' read -r _ slabel bid _ state kind app _ cwd msg alive; do
  [ "$kind" = "-" ] || state="$state/$kind"
  printf '%-6s  %-20.20s  %-7s  %-3s  %-11s  %-40s  %s\n' \
    "${bid: -6}" "$slabel" "$state" "$alive" "$app" "${cwd/#"$HOME"/\~}" "${msg:0:60}"
done
