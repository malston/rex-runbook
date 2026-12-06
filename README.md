# Rex runbook

Operating recipes for driving a fleet of coding agents with
[Rex](https://www.superlogical.com/rex/docs), the terminal multiplexer from
Superlogical. Companion to the herdr runbook; same jobs, Rex commands.

Verified against **rex 0.1.0-preview.21** (API revision 18) on macOS (darwin 27.2.0),
2026-11-19, with Claude Code 2.1.329. Every flag was checked against the installed
`rex <cmd> --help`, the server's own API page (`/llms.txt` on its socket), or the
[official docs](https://www.superlogical.com/rex/docs/llms.txt). Re-swept against
the full docs on 2026-11-27, with Claude Code 2.1.332. Re-verify after an upgrade.
Rex is in beta and its CLI is still moving.

**The docs are ahead of preview.21.** They describe features this server lacks, such
as program resume, without tagging them. Before you copy a command from the docs,
check `rex <cmd> --help` or `rex block inspect`. See
[Versions on this Mac](#versions-on-this-mac) and
[What preview.25 changes](#what-preview25-changes).

Run live on 0.1.0-preview.21, in a scratch session (`rexrb-scratch`) that was
deleted afterwards:

- `new`, `split`, `run --wait`, `wait --for`, `send`, `send-key`, `capture`, `ls`,
  `block ls`, `block call program_status|process|modes`, `events -s|--all --json`
- Claude Code's own status reports: `idle`, `working`, `done`, `blocked/permission`,
  `blocked/question`
- all four scripts, including `rex-fanout.sh --send` against the scratch agent only,
  and the `rex-watch-blocked.sh` loop through blocked, clear, and blocked again
- recipe 3 exactly as written, with `REX_SESSION` and `REX_BLOCK` pointed at a scratch pane
- 2026-11-27: the `ports` method, the `program_status_removed` event, and what a
  pane reports after Claude Code exits cleanly and after `kill -9` while idle,
  blocked, and done; scripts that report `done` or `error` and then exit

Not run: anything in recipe 6 (the one host configured since does not answer),
`rex server stop` and restart behavior in recipe 5, and client actions (`rex do`, `-C`).

## Why this exists

Running several Claude Code sessions in several Rex panes means several places to
look. These recipes collapse that into one shell: queue work, wait for the one that
gets stuck, read results back, without focusing a single pane.

## The one idea that makes it work

Rex has no `agent` command group. Instead, a program can report its own state to the
terminal with an escape sequence, the
[Program Status Protocol (OSC 7501)](https://www.superlogical.com/rex/docs/build/program-status.md),
and Rex stores it per pane. **Claude Code already sends it.** Read it with:

```sh
rex block call -s "$SESSION" -b "$BLOCK" program_status
```

```json
{
  "records": [
    {
      "state": "blocked",
      "kind": "question",
      "app": "claude-code",
      "effective_app": "claude-code",
      "msg": "answer: Do you prefer tea or coffee? (Tea · Coffee)",
      "updated_at": "2026-11-19T22:32:15.309404-07:00",
      "owner": { "pid": 47202, "name": "2.1.329" }
    }
  ]
}
```

Everything below builds on that one call.

## Recipes

| #   | File                                                         | Use it when                                                    |
| --- | ------------------------------------------------------------ | -------------------------------------------------------------- |
| 1   | [prompt-and-wait](recipes/01-prompt-and-wait.md)             | Send work to an agent and block until it settles               |
| 2   | [wait-until-blocked](recipes/02-wait-until-blocked.md)       | Find out which agent needs an answer                           |
| 3   | [spawn-helper-agent](recipes/03-spawn-helper-agent.md)       | Have one agent create and supervise another                    |
| 4   | [run-and-wait-output](recipes/04-run-and-wait-output.md)     | Run a test or server in a pane and check its result            |
| 5   | [keep-sessions-running](recipes/05-keep-sessions-running.md) | Quit, restart, or upgrade without losing agents (docs only)    |
| 6   | [remote-hosts](recipes/06-remote-hosts.md)                   | Run agents on another machine and forward its ports (untested) |
| 7   | [report-program-status](recipes/07-report-program-status.md) | Make your own script show up as an agent                       |

## Scripts

| Script                                                         | Does                                                                           |
| -------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| [`scripts/rex-agents.sh`](scripts/rex-agents.sh)               | List every terminal with its status, across sessions. The missing `agent list` |
| [`scripts/rex-agent-wait.sh`](scripts/rex-agent-wait.sh)       | Send a prompt and wait until the agent is idle, done, or blocked               |
| [`scripts/rex-watch-blocked.sh`](scripts/rex-watch-blocked.sh) | Poll every terminal, notify when one becomes `blocked`                         |
| [`scripts/rex-fanout.sh`](scripts/rex-fanout.sh)               | Send one prompt to every idle Claude Code agent (dry run by default)           |

Every script has `--help` with its exit codes.

## Prerequisites

```sh
rex version        # 0.1.0-preview.21
jq --version       # scripts parse JSON responses
```

## Herdr to Rex

| Herdr                            | Rex                                                               |
| -------------------------------- | ----------------------------------------------------------------- |
| workspace                        | session (`rex new NAME`)                                          |
| tab                              | window (`rex window new -s SESSION NAME`)                         |
| pane                             | block (`rex split`, `rex run`)                                    |
| `herdr agent list`               | `scripts/rex-agents.sh`                                           |
| `herdr agent prompt --wait`      | `rex send` + `rex send-key enter`, or `scripts/rex-agent-wait.sh` |
| `herdr agent read`               | `rex capture -s S -b B --trim --unwrap`                           |
| `herdr agent wait`               | `scripts/rex-agent-wait.sh B` (`rex wait` waits for exit)         |
| `herdr pane run` / `wait-output` | `rex run --wait`, `rex wait --for`, `ports` method (recipe 4)     |
| `herdr pane report-agent`        | print an OSC 7501 sequence (recipe 7)                             |
| `herdr integration install`      | nothing; Claude Code reports status itself (SETUP.md section 4)   |
| herdr skill (`herdr --skill`)    | `rex skill setup`, which also adds a SessionStart hook            |
| `--machine`                      | `-S HOST`                                                         |
| `herdr worktree`                 | no equivalent; `rex new NAME -c "$worktree_dir"`                  |

## Addressing a pane

Every block has a permanent ID such as `block:01a1f76f-e144-738e-b191-f9e535943ecd`.
Per [The CLI](https://www.superlogical.com/rex/docs/automate/cli.md), Rex also
accepts a label, a window position counting from one, or "the end of an ID, at least
four characters long", such as `943ecd`. All of these are **scoped to one session**.
Read IDs fresh:

```sh
scripts/rex-agents.sh
```

```text
BLOCK   SESSION         STATE    APP          CWD                                       MSG
870fca  work-a          idle     claude-code  ~/code/project-a
28a910  work-a          idle     claude-code  ~/code/project-b
a7c5cd  still-canyon    working  claude-code  ~/code/rex-runbook                        Running rex-agents.sh in all modes
943ecd  rexrb-scratch   done     claude-code  ~/code/rex-runbook
27b8fe  rexrb-scratch   done     demo         /private/tmp
```

The shape of a real snapshot from 2026-11-19, with two session and folder names
replaced. While Claude Code ran a tool, `msg` was text based on that tool call's
description: `Reading events and shell-scripting docs...` for a call described as
`Read events and shell-scripting docs...`. A turn with no tool call showed no `msg`.

## Program states

From the protocol spec and the `program_status` method. Every state but `error` was
observed from Claude Code:

| State     | Means                                                                               |
| --------- | ----------------------------------------------------------------------------------- |
| `idle`    | At rest, waiting for the next instruction                                           |
| `working` | Turn in progress                                                                    |
| `done`    | Finished, and the user has not looked yet. Ready for input, like `idle`             |
| `blocked` | Waiting on the user. `kind` is `permission`, `question`, or `auth`; `msg` says what |
| `error`   | Failed and stopped (spec only, not seen from Claude Code)                           |
| none      | `records` is `[]`. Nothing in the pane has reported. A plain shell looks like this  |
| `stale`   | Not a Rex state. The scripts' name for an idle, working or blocked record whose program is gone |

Observed from Claude Code 2.1.329: the folder trust dialog is `blocked/permission`
with `msg` `trust this folder`. An AskUserQuestion dialog is `blocked/question` with
`msg` `answer: <the question> (<option> · <option>)`.

**How long a record lasts.** Per the spec, `working` and `blocked` last "until
replaced, cleared, process exit, or next shell prompt", while `done` and `error`
"survive process exit and shell prompt". Observed with Claude Code 2.1.332 run from
zsh, 2026-11-27:

| Claude Code was               | Ended by  | Record afterwards                                             |
| ----------------------------- | --------- | ------------------------------------------------------------- |
| any state                     | `/exit`   | Gone (`[]`) within a second. Claude Code clears it            |
| `blocked` (AskUserQuestion)   | `kill -9` | Removed by Rex: `program_status_removed`, reason `foreground` |
| `idle`                        | `kill -9` | Still `idle`, owner the dead pid, while zsh sat at the prompt |
| `done`                        | `kill -9` | Still `done`, owner the dead pid                              |

So Rex drops `working` and `blocked` when the foreground process goes away, but keeps
`idle` and `done`, which the spec allows. A pane showing `idle` or `done` can be a
bare shell where a typed prompt would run as a command.

That is why the scripts check liveness. Each record has an `owner`, the pid and name
of the foreground process when the report arrived. `rex-agents.sh` shows a `RUN`
column (`alive` in `--tsv`): `yes` when that process is still the pane's foreground
process or one of its ancestors, `no` when it is not, `-` when Rex recorded no owner.
An `idle` record with a dead owner shows as `stale`. `done` and `error` keep their
state, because a script that reports `done` and exits is doing what the spec asks.
`rex-agent-wait.sh` and `rex-fanout.sh` never type into a pane where `RUN` is `no`.
The check is in [`scripts/lib/root-record.jq`](scripts/lib/root-record.jq).

The two reads, `program_status` and `process`, are separate calls. A program that
exits between them looks dead for one read, which an early test hit, so
`rex-agent-wait.sh` reads again before it acts on a dead owner.

## Traps

**`-b FULL_ID` fails across sessions inside Rex.** Inside a Rex pane, `REX_SESSION`
is set and every command scopes to it. `rex block call -b block:01a1...` for a block
in another session failed with `block target "..." not found` and exit 3, even with
the full ID. The same call with `env -u REX_SESSION` succeeded; unsetting only
`REX_BLOCK` did not help. So scripts behave differently inside and outside Rex.
Always pass `-s SESSION` with `-b`; then both work.

This is intended. The `target.resolve` API method says the session scoping "applies
to full IDs too, so a window or block query for the full ID of a block in another
session is `not_found`". preview.25 changes which variable sets the scope; see
[What preview.25 changes](#what-preview25-changes).

**Rex's own exit codes** (from [The CLI](https://www.superlogical.com/rex/docs/automate/cli.md)):
0 succeeded, 1 failed, 2 invalid command line, 3 "a target was not found or was
ambiguous", 4 "the server could not be reached". 3 was observed; 4 was not.

## Where to run these

Any terminal works: `rex` finds the local server itself, so the scripts run inside or
outside a Rex pane. Inside one, `rex-agent-wait.sh` and `rex-fanout.sh` also refuse
to type into `$REX_BLOCK`, your own pane. Recipe 3 needs `REX_SESSION` and `REX_BLOCK`,
so it runs only inside Rex.

## More traps

**`rex wait` does not wait for an agent.** It returns when the pane's process exits.
On a Claude Code pane, `rex wait --for 3s` timed out with exit 1. Use
`scripts/rex-agent-wait.sh`, which polls `program_status`.

**The first status read after a prompt can be stale.** Right after `send` +
`send-key enter`, `program_status` still read `idle` for one poll before it changed
to `working`. A wait that accepts `idle` immediately returns before the turn starts.
Compare `updated_at` with the value from before the send. `rex-agent-wait.sh` does.

**`rex block ls -A --json` is refused** (`requires one session. Pass -s SESSION`).
`rex block ls -A` without `--json` prints the table for every session. `rex-agents.sh`
loops over `rex ls --json` instead.

**A bad `-c` directory is silent.** `rex run -c /nonexistent/dir` exited 0 and the
pane started in `$HOME`. Check the path before you pass it.

**`capture` on Claude Code returns one screen.** Claude Code runs on the alternate
screen (`rex block call ... modes` reports `"screen":"alternate"`), which has no
scrollback. A capture returned 63 lines: the visible part of the conversation.
For a long answer, ask the agent to write it to a file and reply with the path.

**A crashed agent leaves the pane in a broken mode.** After `kill -9` of Claude
Code, mouse reporting stayed on (`rex block call ... modes` listed
`mouse_event_normal`, `mouse_event_any`, `mouse_format_sgr` and more). Mouse movement
over the pane then arrived as input, so text sent with `rex send` reached zsh as
`28M35printf ...` and failed. Fix it with:

```sh
rex block call -s "$session" -b "$block" reset
```

Per the method's description it resets "the terminal to its starting state and
clear[s] the screen and scrollback. The program keeps running". Verified: mouse
modes went off, typed text worked again, and the stale status record was gone too.

**`split --json` names the original pane `anchor_id`.** The shell-scripting doc still
shows `anchor_block_id` (checked 2026-11-27). The new pane is `.block_ids[0]` in both.

**`ListAgents` is not Rex.** Claude Code's built-in session list answers "what
agents are running" machine-wide without touching Rex. Ask for `rex-agents.sh` or
`program_status` by name.

**The Mac app can notify without a script.** Per
[Mac Settings](https://www.superlogical.com/rex/docs/reference/mac-settings.md),
Settings > Notifications > Program Activity has "Show system notifications" ("when
a program reports a status while Rex is in the background... Clicking it opens the
program's tab"), a Dock badge, sounds, and per-state toggles for Working, Blocked,
Error and Done. Not checked in the app. `rex-watch-blocked.sh` is still useful from
a terminal, over SSH, or for scripting.

## Versions on this Mac

Observed 2026-11-27. Three versions are installed at once:

| Part                                  | Version          | How to check                       |
| ------------------------------------- | ---------------- | ---------------------------------- |
| Rex.app                               | 0.1.0-preview.35 | `rex client ls` (client column)    |
| Running server, and `rex` on `PATH`   | 0.1.0-preview.21 | `rex server status`, `rex version` |
| Staged server, not running            | 0.1.0-preview.25 | `.../RexServer/Versions/2147/`     |

The preview.25 server appeared under `Versions/2147` on 2026-11-26. The running
server (started 2026-11-19) has not picked it up. Per [Upgrading](https://www.superlogical.com/rex/docs/linux/upgrading.md),
"Rex for Mac and the server don't need to be the same version, and either one can be
newer." The app's Settings > Server > Rex Server > Compatibility is where it offers
"update or restart the server when appropriate". Restarting ends every running
program (recipe 5). The runbook stays on preview.21 until that happens.

## What preview.25 changes

From preview.25's own `rex skill show` and `--help`, read without running it. None
of this was exercised.

- **`REX_SESSION` is no longer documented.** The agent guide now says only "Rex sets
  `REX_BLOCK` when it opens a terminal." Whether preview.25 still sets `REX_SESSION`
  was not checked. Commands "work in your session unless you pass `-s`", and "a
  pane's full ID also names the session that holds it", so `-s "$REX_BLOCK"` selects
  your session. The guide says to pass that to `rex events`, `rex client ls` and
  `rex api call`, which do not default to your session.
- **Recipes 3 and 4 depend on the variable.** They pass `-s "$REX_SESSION"` on nearly
  every line. On preview.21, an empty `-s ""` acts like no `-s` at all: it used
  `REX_SESSION`, and with that unset, `rex block ls -s ""` listed every session.
  preview.25 says commands without `-s` use your session, so they may still work.
  After the server restarts on preview.25, check `echo "$REX_SESSION"` in a new
  pane; if it is empty, use `-s "$REX_BLOCK"` instead. The four scripts take session
  IDs from `rex ls`, not from the variable.
- **`forward open --no-open` is now `--url-only`.** Recipe 6 uses the old flag.
- **New: `rex cp`** copies files to or from a host, like `scp`.
- **New: `-S ssh://HOST`** reaches a host over your own `ssh` without adding it first.
- **New: `rex window move --to SESSION`** moves a tab, programs still running, to
  another session.
- **Servers in a kept-open pane.** The guide now says not to start a dev server as the
  pane's own program with `--keep-open`, because "a pane kept open runs nothing and
  accepts no input". Start a shell pane and `send` the command instead. Recipe 4 does.
- **Conflict to check:** the guide says `rex events` without `-s` "follows every
  session on the server", but preview.25's `events --help` still says it follows only
  session creation, removal, and state changes.
- **Program resume** ([Session Restore](https://www.superlogical.com/rex/docs/features/session-restore.md))
  is in the docs. preview.21 does not have it, and it was not checked on preview.25.

## Setup

What is installed on this machine, and how to verify it: [SETUP.md](SETUP.md).
