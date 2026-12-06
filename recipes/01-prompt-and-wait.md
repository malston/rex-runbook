# 1. Send work to an agent and wait for it

Queue a prompt into any Claude Code pane and block until that agent settles,
without focusing it.

```sh
scripts/rex-agent-wait.sh --timeout 120 943ecd "summarize the open blockers in one paragraph"
rex capture -s "$session" -b "$block" --trim --unwrap | tail -n 60
```

`943ecd` is the last six characters of the block ID, from `scripts/rex-agents.sh`.
The script finds the session itself.

Verified on rex 0.1.0-preview.21, 2026-11-19, against a Claude Code pane in a scratch
session: prompt then `done` (2.8s for a one-word reply), `blocked/question` with exit
3, refusal while blocked with exit 5, and refusal of your own pane with exit 2.

## By hand

The script does three things you can do yourself:

```sh
before=$(rex block call -s "$session" -b "$block" program_status | jq -r '.records[0].updated_at')
rex send -s "$session" -b "$block" 'summarize the open blockers in one paragraph'
rex send-key -s "$session" -b "$block" enter
# poll until updated_at differs from $before and state is idle, done, blocked, or error
rex block call -s "$session" -b "$block" program_status | jq -c '.records[0] | {state, kind, msg, updated_at}'
```

`rex send` types the text and does not press Return. `send-key enter` submits it.

Compare `updated_at`. The first read after the send can still be the old `idle`
report, so "wait until idle" alone returns before the turn has started.

## Command shape

```text
rex send     -s SESSION -b BLOCK [TEXT]          # TEXT, or stdin when omitted
rex send-key -s SESSION -b BLOCK KEY...          # enter, ctrl+c, down, shift+g
rex block call -s SESSION -b BLOCK program_status
rex capture  -s SESSION -b BLOCK [--trim] [--unwrap] [--format text|html|vt]

scripts/rex-agent-wait.sh [-s SESSION] [--timeout SECONDS] [--interval SECONDS] BLOCK [PROMPT]
```

Always pass `-s` with `-b`. See the README trap on cross-session IDs.

## Script exit codes

| Exit | Means                                                             |
| ---- | ----------------------------------------------------------------- |
| 0    | Settled: `idle` or `done`                                         |
| 1    | Timed out, rex unreachable, the block is gone, no status, or the agent stopped running |
| 2    | Bad arguments, or the target is your own pane                     |
| 3    | `blocked`: it needs an answer. Capture the pane to see the dialog |
| 4    | `error`: the program reported failure                             |
| 5    | Not sent: the agent was `working` or `blocked`                    |

A timeout does **not** mean the prompt was lost. Capture the pane before retrying,
or you will submit the same work twice.

The script refuses to type into a pane whose status came from a program that is no
longer running (`RUN no` in `rex-agents.sh`): the pane is likely a bare shell, where
the prompt would run as a command. Verified 2026-11-27 against panes where Claude
Code was killed with `kill -9` while `idle` and while `done`: exit 1, nothing typed.
Without a prompt, a script that reports `done` or `error` and then exits still
returns 0 or 4. Verified with a three-line reporter script.

## Reading the answer back

Claude Code draws on the alternate screen, which has no scrollback. `rex capture`
returns what is on screen now, about one terminal height. For short answers that
is enough. For long ones, ask the agent to write the answer to a file and reply
with only the path, then read the file. Use that as a fallback, not in every prompt.

## Answering a dialog

`rex send` types into whatever is on screen, including a dialog. To answer one,
capture first, then press the keys the dialog asks for:

```sh
rex capture -s "$session" -b "$block" --trim | tail -n 15
rex send-key -s "$session" -b "$block" down
rex send-key -s "$session" -b "$block" enter
```

Verified on the folder trust dialog (`down`, `enter` selects "Yes, I trust this
folder") and an AskUserQuestion dialog (`enter` picks the first option).
