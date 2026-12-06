# 5. Keep agents running when you quit, restart, or upgrade

Sessions live in the Rex server, not in the app. Closing Rex.app or disconnecting
leaves every pane and agent running. Stopping the server ends every program in it.

Verified on rex 0.1.0-preview.21: `rex server status`, `rex server start --help`,
`rex server stop --help`, and that `program_resume_records` does not exist (2026-11-27).
Everything else is from the docs pages linked below and was not exercised, because
stopping the server ends the agents writing this.

## Check what is running

```sh
rex server status     # endpoint, version, started, sessions count, log path
rex ls                # sessions by label
scripts/rex-agents.sh # every pane with a status
```

## What ends your agents

From `rex server stop --help`: "Stopping the server ends every program running in
its sessions."

```sh
rex server stop --if-idle   # stops only with no sessions and no other clients; exit 1 otherwise
```

`--if-idle` against a server too old to support it "leaves the server running and
exits with status 4". `--discard` also deletes the saved sessions. Never run plain
`rex server stop` from a pane in the fleet you want to keep.

## What comes back after a restart

From [Session Restore](https://www.superlogical.com/rex/docs/features/session-restore.md):

> When you restart a Rex Server, it restores all your sessions, tabs, and panes
> with their labels. If a pane was running a program that supports the Program
> Resume Protocol, then it will restart that program. Otherwise, it will restart
> your shell in the working directory you were in when the server last exited.

Restore is in preview.21: `rex server start` has `--restore` (default true), "restore
the saved sessions (false starts without them and saves nothing)". What it actually
brings back on preview.21 was not tested.

**Program resume is not in preview.21.** The docs do not tag it as newer, but
`rex block call -b "$REX_BLOCK" program_resume_records` fails on preview.21 with
`no method "program_resume_records"`. On this server, plan for each Claude Code pane
to come back as a shell in its directory, and reopen the conversation with
`claude --resume`.

### Claude Code resume, on a newer server

From the docs, not tested here. Claude Code "comes back in the same pane, in the
same conversation, with the flags the rule keeps, such as `--model opus`". It needs:

> - The hook that `rex skill setup` installs. ... The hook tells the terminal how to
>   start the session again.
> - A trust rule that trusts the command. Rex ships one for Claude Code.
> - A shell that Rex can start a program through: bash, zsh, fish, nushell, sh,
>   ash, dash, ksh, mksh, oksh, pdksh, or yash.

Things worth knowing before relying on it:

- **The environment is new.** "A variable you exported by hand before starting it is
  gone."
- **Some flags are dropped.** Per
  [Resume Rules](https://www.superlogical.com/rex/docs/customize/resume-rules.md),
  the `claude` rule keeps flags such as `--model`, `--permission-mode` and
  `--dangerously-skip-permissions`, and drops `--continue`. "A Claude Code started
  with `--print`, or with any flag the rule doesn't list, is not resumed."
- **Saved commands are plain text.** "Rex saves the command a restart runs, with every
  flag the rule keeps, such as a system prompt passed to Claude Code, in plain text."
- **One try only.** "Rex already tried to resume the same saved program once, for
  example before a crash. It never tries twice."
- **The first restart from preview.21 likely resumes nothing.** A pane resumes only
  from a record its program reported while it ran, and preview.21 has no resume
  records. This is an inference from the docs, not tested.

To check a pane on a server that has it:

```sh
rex block call -b "$REX_BLOCK" program_resume_records   # chosen, trusted, command
rex config check                                        # rules in force
rex server logs                                         # after a restart: resuming / not resuming
```

`untrusted_reason` and the log's `reason` values are listed on the Session Restore
page. Turn the shipped rules off in `init.lua` with
`rex.set("resume.defaults", false)`.

## Upgrades

From the [upgrading doc](https://www.superlogical.com/rex/docs/linux/upgrading.md),
for Linux:

| Server          | On upgrade    | Sessions | Runs the new version    |
| --------------- | ------------- | -------- | ----------------------- |
| Shared server   | Restarts      | Restored | Right away              |
| Login server    | Restarts      | Survive  | Right away              |
| Account servers | Keep running  | Survive  | When their sessions end |
| Personal server | Keeps running | Survive  | When it stops           |

"Restored" means the layout comes back and the programs do not: "Restarting the
shared server ends every program in its sessions... each pane with a new shell, and
only programs that can resume come back."

For a personal server the doc separates two cases: one "that a `rex` command started
stops on its own once it's idle, so it picks up the new version by itself", and one
"started with `rex server start` keeps running the old version until you stop it".

**On this Mac** a launchd job runs the server, which neither case describes. Observed:
the running server is still preview.21 (started 2026-11-19) while the app is preview.35
and a preview.25 server sits staged. See
[Versions on this Mac](../README.md#versions-on-this-mac). Per
[Mac Settings](https://www.superlogical.com/rex/docs/reference/mac-settings.md),
Settings > Server > Rex Server > Compatibility shows the mismatch and lets you
"update or restart the server when appropriate", and Settings > Server > Server
Version chooses the server channel. Restarting from there ends every running program,
like `rex server stop`. Do it when no agent is mid-task.

The agent guide says "Several versions of Rex may be running at once. Don't terminate
Rex processes or restart the server unless the user asks."

## Start at boot

`rex server install` makes the server start on its own: a systemd user unit with
lingering on Linux, a Windows Service on Windows. The help says "Linux with systemd
and Windows are supported so far. Elsewhere, `rex server start` starts a server that
runs until the machine restarts." On this Mac, launchd runs the server as
the job `com.superlogical.rex.server.<hash>` (`launchctl list | grep rex`), as
`rex server run --listen unix://...`. Who installed that job was not traced.

## Traps

**A `rex` command can start a server.** `--autostart` ("start a missing local server")
is on by default, so with no server running, a check like `rex ls` starts one. Scripts
that only want to check should pass `--autostart=false`, as `rex-agents.sh` does.

**`REX_SERVER` that does not answer falls back silently.** From the agent guide: if
that address does not answer, Rex uses this machine's server without an error. Do
not set `REX_SERVER` by hand; use `-S` (recipe 6).
