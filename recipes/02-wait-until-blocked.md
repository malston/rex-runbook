# 2. Find out which agent needs an answer

```sh
scripts/rex-watch-blocked.sh --once
```

```text
22:35:01  BLOCKED  27b8fe  rexrb-scratch  auth  Password needed
```

Run it without `--once` in a spare pane to get a macOS notification the moment any
pane becomes `blocked`:

```sh
scripts/rex-watch-blocked.sh --interval 10 --quiet
```

Verified on rex 0.1.0-preview.21, 2026-11-19: `--once` with nothing blocked, and with
a scratch pane reporting `blocked/auth` by hand (recipe 7). The loop was run with
`--interval 1` while the pane went blocked, idle, blocked: it printed `BLOCKED` once,
then `all clear`, then `BLOCKED` again. Re-run 2026-11-27: same result, and the
macOS notification appeared on screen as "Agent blocked: rexrb-sweep 0b97bd / needs
an answer (/private/tmp)" with a Show button.

**A poll is slow on a big fleet.** Each pane costs two `rex block call` round trips
(`program_status` and `process`). With 28 panes in 9 sessions, one scan took 4.6s,
so `--interval 10` means a check about every 15s. The watcher scans once per poll.
For faster reaction, use the event stream below, or the app's own notifications.

A crashed agent does not notify as blocked: killing Claude Code while `blocked` made
Rex remove the record. See [Program states](../README.md#program-states).

## By hand

The whole fleet at once:

```sh
scripts/rex-agents.sh | awk 'NR == 1 || $3 ~ /^blocked/'
```

One pane:

```sh
rex block call -s "$session" -b "$block" program_status \
  | jq -r '.records[0] | select(.state == "blocked") | "\(.kind)  \(.msg)"'
```

`kind` says what it is waiting for and `msg` says why:

| `kind`       | Seen from Claude Code as                                |
| ------------ | ------------------------------------------------------- |
| `permission` | Folder trust dialog, `msg` `trust this folder`          |
| `question`   | AskUserQuestion, `msg` `answer: <question> (<a> · <b>)` |
| `auth`       | Not seen from Claude Code; reported by hand in the test |

## Event stream instead of polling

`rex events --all` pushes each status change as it happens, from every session.
Follow both events: `program_status_changed` for reports, and
`program_status_removed` for records that go away, such as when Claude Code exits
or a program sends `state=clear`. Without the second, a pane can look stuck in
`blocked` after its agent has gone.

```sh
rex events --all --json \
  | jq --unbuffered -c 'select(.payload.event.payload.name? | IN("program_status_changed", "program_status_removed"))
      | .payload.session_id as $s | .payload.event.payload
      | {session_id: $s, block_id, event: .name, state: .payload.record.state, kind: .payload.record.kind,
         msg: .payload.record.msg, removed: .payload.ids, reason: .payload.reason}'
```

```text
{"session_id":"session:...","block_id":"block:...","event":"program_status_changed","state":"blocked","kind":null,"msg":null,"removed":null,"reason":"report"}
{"session_id":"session:...","block_id":"block:...","event":"program_status_removed","state":null,"kind":null,"msg":null,"removed":[""],"reason":"clear"}
```

Verified 2026-11-19 (changed) and 2026-11-27 (both). `removed` lists record ids; `""`
is the root record. Killing Claude Code while `blocked` sent `program_status_removed`
with reason `foreground`; killing it while `idle` sent nothing and the record stayed. Use
`-s SESSION` in place of `--all` to follow one session.
Plain `rex events`, with neither, shows session lifecycle only, not terminal events.
The record sits two `payload` levels down, under the block event's own `payload`.

The raw event, verified:

```json
{
  "type": "session_event",
  "payload": {
    "session_id": "session:01a1f76f-...",
    "event": {
      "type": "block_event",
      "payload": {
        "block_id": "block:01a1f76f-...",
        "creator_name": "com.superlogical.terminal",
        "name": "program_status_changed",
        "payload": {
          "id": "",
          "record": {
            "state": "blocked",
            "kind": "permission",
            "app": "demo",
            "effective_app": "demo",
            "msg": "Approve deploy?",
            "updated_at": "...",
            "owner": { "pid": 65630, "name": "zsh" }
          },
          "reason": "report"
        }
      }
    }
  }
}
```

`rex-watch-blocked.sh` polls instead, which is simpler to reason about: each poll is
the full current state, so a missed event cannot leave it wrong. The stream is the
better base for something that must react within a second.
Killing `rex events` prints `Error: interrupted` on stderr; that is expected.

For a long-running reaction, a Lua handler on `terminal.program_status_changed`
is the documented route. Per
[Lua Events](https://www.superlogical.com/rex/docs/automate/lua-events.md), `rex.on`
"only works in a script run with `rex do`"; a handler registered in `init.lua` "is
reported as a warning and never called". Run it with `rex do script.lua --all` to
hear every session. Not tried here.

## In the app

Per the [protocol doc](https://www.superlogical.com/rex/docs/build/program-status.md),
Rex.app marks sessions with blocked or finished work in the session picker, and
unfocused tab headers show a spinner or a blocked symbol.

Per [Mac Settings](https://www.superlogical.com/rex/docs/reference/mac-settings.md),
Settings > Notifications > Program Activity can also send a macOS notification
"when a program reports a status while Rex is in the background", badge the Dock
icon, and play sounds, each switchable per state (Working, Blocked, Error, Done).
That covers what `rex-watch-blocked.sh` does, without polling, while the app runs.
Neither was checked in the app.
