# Setup record

What is installed on this machine for Rex, as observed 2026-11-19 and rechecked
2026-11-27. Nothing on this page was changed by writing the runbook; it records the
state so it can be checked and replayed.

## 1. Install

Rex is in beta. The [installation page](https://www.superlogical.com/rex/docs/installation),
as of 2026-11-27 (it changed after 2026-11-19): "the macOS application and the Linux,
FreeBSD and Windows server are available to all testers. The iOS and Windows
applications are available to testers who enroll."

- **macOS app:** the download is behind a Discord login on that page.
- **Linux server:** the
  [Linux installation doc](https://www.superlogical.com/rex/docs/linux/installation.md)
  shows the installer script. By default it adds the Rex repository to apt, dnf,
  zypper, pacman, or apk. With `--tarball` it instead installs "only the `rex`
  binary, into `/usr/local/bin`, with no services":

  ```sh
  curl -fsSL https://pkgs.superlogical.com/rex/install.sh | sh                   # repository + package
  curl -fsSL https://pkgs.superlogical.com/rex/install.sh | sh -s -- --tarball   # binary only
  ```

  `--channel stable|preview|snapshot` picks the release channel. Not run here.

On this Mac the `rex` CLI ships inside the app:

```text
/Users/you/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex
```

```sh
rex version
```

```text
rex 0.1.0-preview.21
commit: 202b1b3fc0219883112258a8d0f9f95e2d47daa9
built: 2026-11-17T18:23:18Z
api: revision 18 (supports 0 to 18)
```

`rex --version` is not a flag; it fails with `unknown flag: --version`.

## 2. The server

```sh
rex server status
```

```text
endpoint: unix:///Users/you/Library/Application%20Support/rex/server.sock
started: 2026-11-20T05:14:02Z
version: 0.1.0-preview.21
api: revision 18 (supports 0 to 18)
exit-empty: false
tailscale: disabled
log: /Users/you/Library/Application Support/rex/servers/<hash>.log
```

That is the 2026-11-19 output. By 2026-11-27, with the same server process still
running, it showed `tailscale: running` with a `*-rex.<tailnet>.ts.net` name, and
`rex hosts check` listed one host over Tailscale, unreachable. Those were set up
outside this runbook. The app was preview.35 and a preview.25 server was staged; see
the README's "Versions on this Mac".

The server documents its own API as Markdown on its socket. It always matches the
running version, which makes it the reference to trust over the website:

```sh
curl -s --unix-socket "$HOME/Library/Application Support/rex/server.sock" http://rex/llms.txt
```

On Linux the socket is in `$XDG_RUNTIME_DIR/rex`, usually `/run/user/<uid>/rex`,
and logs and state are in `~/.local/state/rex`, per
[Server Modes](https://www.superlogical.com/rex/docs/linux/server-modes.md). "FreeBSD
has no `/run/user`, so there the socket is in `~/.local/state/rex/run`", and the same
goes for Linux machines without it, such as many containers. The
[exe.dev post](https://blog.exe.dev/rex) fetches the API page there with
`curl -s --unix-socket /run/user/$(id -u)/rex/server.sock http://rex/llms.txt`.

## 3. The agent skill and hook

```sh
rex skill status
```

```text
Claude Code (found)
  skill  current      ~/.claude/skills/rex
  hook   current      ~/.claude/settings.json

Codex (found)
  skill  current      ~/.agents/skills/rex
  hook   current      ~/.codex/hooks.json

OpenCode (found)
  skill  current      ~/.agents/skills/rex
  hook   unsupported

Pi (found)
  skill  current      ~/.agents/skills/rex
  hook   unsupported
```

`rex skill setup` installed both. It is safe to rerun.

**The installed `SKILL.md` is a stub.** It is 13 lines and tells the agent to run
`rex __internal skill` and follow what it prints. The real guide (531 lines) comes
from the binary, so upgrading Rex updates what agents know without rerunning setup.
`rex skill show` prints the same guide for reading.

Unlike herdr, there is nothing to reinstall after an upgrade unless `rex skill
status` says `outdated`.

**The hook** runs at Claude Code session start and tells the agent it is in Rex:

```text
REX_SERVER=unix:///Users/you/Library/Application%20Support/rex/server.sock
REX_SESSION=session:01a1f76a-86c8-7cbd-b215-df5fe7b1d1a5
REX_BLOCK=block:01a1f76a-86c8-7f36-b5c2-5e56e7a7c5cd
```

Every Rex terminal also has these as environment variables. An agent started
outside Rex has none of them; it can still run `rex`, which finds the server itself.

Per the [agents doc](https://www.superlogical.com/rex/docs/automate/agent-skill.md),
Claude Code runs no hooks in a folder it has not trusted, and Codex needs the hook
approved with `/hooks`.

## 4. Agent status needs no setup

Claude Code 2.1.329 sends OSC 7501 program status on its own. No integration was
installed for it, unlike herdr's `herdr integration install claude`. Verified by
reading `program_status` on a Claude Code pane through `idle`, `working`, `done`,
and `blocked`. See [README](README.md#program-states).

The evidence that this is Claude Code and not Rex's hook:

- Rex's only entry in `~/.claude/settings.json` is a `SessionStart` hook running
  `rex __internal session-start --agent claude ...`. Nothing fires per turn.
- A new pane in an untrusted folder reported `blocked/permission` (`trust this
folder`) while the trust dialog was up. Per the Rex agents doc, Claude Code "runs no
  hooks at all until you trust the folder", so that report cannot have come from a hook.

## 5. Shell completion

Not installed. `rex completion` exists. If you add it, follow the zsh `fpath`
steps in the herdr runbook's SETUP.md, with `rex completion zsh` in place of
`herdr completion zsh`. `rex completion --help` lists `bash`, `zsh`, `fish`,
`powershell`, and `nu`.

## Replay on a new machine

```sh
rex version          # confirm the CLI is on PATH
rex skill setup      # skill and hook for every agent Rex finds
rex skill status     # every line should say current or unsupported
```

Start a new agent session inside Rex afterwards; the hook only runs at session start.
