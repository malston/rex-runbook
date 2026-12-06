# 7. Make your own script show up as an agent

Any program can report `working`, `blocked`, `done`, `idle`, or `error` by printing
one escape sequence. Rex stores it per pane, `rex-agents.sh` lists it,
`rex-agent-wait.sh` waits on it, and `rex-watch-blocked.sh` notifies on it.

```sh
status() {   # status STATE [MESSAGE]
  printf '\e]7501;state=%s:app=my-tool:msg=%s\e\\' "$1" "$(printf '%s' "${2:-}" | base64 | tr -d '\n')"
}
status working "Syncing photos"
rsync -a ~/Photos backup:/photos && status done "Photos synced" || status error "rsync failed"
```

That function is the one from the
[Program Status Protocol doc](https://www.superlogical.com/rex/docs/build/program-status.md),
with `app` added. Verified on rex 0.1.0-preview.21, 2026-11-19, in a scratch zsh pane,
reading back with `rex block call ... program_status` and `rex events -s --json`.

## What was observed

| Printed                                            | `program_status` record afterwards                         |
| -------------------------------------------------- | ---------------------------------------------------------- |
| `state=blocked:kind=permission:app=demo:msg=<b64>` | `state: blocked, kind: permission, msg: "Approve deploy?"` |
| `state=done:app=demo`                              | `state: done`, no `kind`, no `msg`                         |
| `state=blocked:kind=auth:...`                      | `rex-watch-blocked.sh --once` printed it as `auth`         |
| `state=working:app=demo`                           | `rex-agent-wait.sh --timeout 2` timed out with exit 1      |

`owner` in each record was the shell (`zsh`), the foreground process when the report
arrived.

## Rules from the spec

- **Each report replaces its record.** Repeat `app` (and `title`) in every report.
- **`msg` and `title` are base64** of one line of UTF-8. A control character, newline
  included, discards the whole report.
- **`kind`** applies to `blocked` only: `permission`, `question`, or `auth`.
- **`progress=0..100`** applies to `working` and `blocked`.
- **`id=a/b`** makes a child record, for a tool with several workers. The scripts
  here read the root record only.
- **`state=clear`** removes the record; with no `id`, every record on the pane.
- **Report `done` or `error` just before exiting**, so a record is left to find.

## Records outlive the prompt here

The spec says a terminal must drop `working` and `blocked` records "when the process
attached to the terminal exits, or a new shell prompt begins (OSC 133 `A`)". In the
test, a `blocked` and a `working` record printed from an interactive zsh were still
there after the prompt returned. That fits the spec rather than breaking it:

- **No prompt marks.** Nothing in `~/.zshrc` and friends, or in
  `starship init zsh --print-full-init` (starship 1.27.0), sends OSC 133. The Rex docs
  do not say whether Rex adds the marks itself.
- **No process exit.** The reporter was zsh, the pane's own process, which kept running.

So do not count on the prompt to clear a record. Send `state=clear` or `state=idle`
yourself, and report `done` or `error` before exiting. A program that is killed cannot
do either. Rex drops a `working` or `blocked` record when the foreground process goes
away, but an `idle` or `done` one stays, which is why the scripts check whether the
record's `owner` still runs (README, Program states). A `done` or `error` record
from a script that has exited keeps its state: with the three-line script below,
`rex-agent-wait.sh` returned 0 for `done` and 4 for `error`, verified 2026-11-27.

```sh
#!/bin/sh
printf '\033]7501;state=working:app=demo\033\\'
sleep 2
printf '\033]7501;state=done:app=demo\033\\'
```

## Herdr difference

Herdr's `pane report-agent` needs a pane ID, a source, and an increasing `--seq`.
Rex needs none of that: the sequence goes to whatever terminal the program writes
to, so it also works from a script run over plain `ssh` inside a Rex pane. That last
part follows from how escape sequences work and was not tested.
