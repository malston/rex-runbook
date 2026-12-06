# 6. Drive agents on another machine

A host is another machine running a Rex server. With `-S HOST`, every command in this
runbook runs there instead, and the agents keep running when this Mac disconnects.
The [exe.dev post](https://blog.exe.dev/rex) ("Rex-on-exe") makes the case for it:
VMs isolate agents and let them run in parallel. The three commands quoted from that
post below were checked against the page.

**Mostly not exercised.** As of 2026-11-27 one host is configured, over Tailscale, and
`rex hosts check` reports it `not reachable from here ... timed out`. The one live check:
`rex -S ssh://nohost.invalid ls` made preview.21 run ssh, which failed with
`Could not resolve hostname`, so preview.21 accepts `ssh://` addresses. Everything
else is from the installed `--help`, the agent guide (`rex skill show`), and
[Remote Access](https://www.superlogical.com/rex/docs/linux/remote-access.md). Run the
checks in order the first time and fix this page with what you see.

## Reach a host over SSH

SSH is what the docs recommend first: "This is the recommended starting path for
accessing Rex remotely." Rex runs your own `ssh`, "so it uses your own keys, agents,
config, etc."

```sh
rex -S ssh://alice@devbox ls                 # no setup beyond ssh access
rex hosts add devbox ssh://alice@devbox      # then: rex -S devbox ...
```

The address form is `ssh://[USER@]HOST[:PORT][/SOCKET]`. "Without a socket, Rex finds
the SSH user's personal server or starts it if none is running." On the host, `rex`
must be on the `PATH` that ssh sessions get, or in `~/.local/bin`.

`rex hosts add LABEL ENDPOINT...` takes several endpoints, tried in turn.

## Install Rex on a host

```sh
rex server install ssh://user@devbox --label devbox
```

From `rex server install --help`: it installs Rex on the other machine with the
installer's `--user` mode (into `~/.local/bin`, no sudo), runs `rex server install`
there, connects through SSH, and adds the machine to your hosts. It prints each
remote command and asks before each change; `--yes` answers yes to all. `--package`
installs the system package through sudo instead. `--channel` picks `stable`,
`preview` or `snapshot`; match the channel to this Mac's. "Only Linux machines are
supported so far."

For an [exe.dev](https://exe.dev) VM, the post's flow is:

```sh
ssh exe.dev new                                  # creates a VM, prints its name
rex server install ssh://<your-vm-name>.exe.xyz  # run inside a Rex terminal
```

**On a host several people use, pick the server mode first.** Per
[Shared Server](https://www.superlogical.com/rex/docs/linux/shared-server.md),
"Members of the `rex` group can connect to it, and every program they start runs as
`rex`", so agents there run with that account's files and credentials. The
[login server](https://www.superlogical.com/rex/docs/linux/login-server.md) runs each
person as their own OS account. `rex server install` sets up a personal server.

**Linux hosts end your sessions at logout unless linger is on.** Remote Access: "your
personal server's socket goes away when you log out which will kill all your running
sessions. Enable linger with `loginctl enable-linger` to prevent this."
`rex server install` (without `--user`) turns lingering on, unless "the system does
not let you", in which case it says how an administrator can.

## Use it

```sh
rex hosts check --json                    # which hosts answer from here
rex -S devbox new Tests --json            # save .session_id as remote_session
rex -S devbox run -s "$remote_session" --label Tests --keep-open --focus=false --json --wait \
  -- sh -c 'cd -- "$HOME/code/app" && exec npm test'
rex -S devbox capture -s "$remote_session" -b "$test_block" --trim
```

Rules from the agent guide:

- **Put `-S` before the command, with the full label.** `dev` does not select `devbox`.
- **Nothing local carries over.** `-S` ignores `REX_SESSION` and `REX_BLOCK`, paths
  and programs differ, and `localhost` means the host.
- **Change directory inside the command.** A remote terminal starts in the home
  directory, and so does `-c` with a directory that does not exist, without an error.
- **If the host does not answer, stop.** Do not run the work locally instead.

The scripts here do not take `-S` yet. They talk to the local server only.

## Forward a port

To reach a dev server running in a remote pane:

```sh
rex -S devbox forward open --no-open -s "$remote_session" "$server_block"   # prints a local URL
rex -S devbox forward ls -A
rex -S devbox forward close -s "$remote_session" --all
```

- **The forward lives on the host.** Its block "is kept in the terminal's session", so
  list and close it with the same `-S`. A plain `rex forward ls` asks this Mac.
- **Pass `-s` for a short ID or label.** `--session` "says which session to look for
  the terminal in", and `-S` ignores `REX_SESSION`.
- **`forward ls` is per session.** `-A` lists every session; `forward close` takes
  forward IDs, or `--all` or `--orphaned` within one session.
- **preview.25 renames `--no-open` to `--url-only`.**

`forward open` finds the port the block's program listens on (the same data as the
`ports` method in recipe 4). If it listens on several, it lists them and forwards none.
`rex forward share 3000` goes the other way, like `ssh -R`.
`rex forward new -L 5553:localhost:8080` does several at once. A forward runs until
interrupted, so start it in a pane or in the background.

## Transport

Remote Access lists six listeners: SSH, built-in Tailscale, Tailscale Serve, a tailnet
address, plain HTTP, and another VPN; the last two need `--allow-anonymous` and do not
identify callers. This Mac's server already runs built-in Tailscale
(`rex server status` shows `tailscale: running`). Before widening access, read the
doc's warning: "A connection to a server can do anything that server can".

A `unix://` endpoint through your own `ssh -L` forward also works, but per
`rex hosts add --help` only "on a device where the path exists". Prefer `ssh://`.

**Host lists: the docs and the CLI disagree.** Remote Access says "`rex hosts` today is
CLI-only. It doesn't sync to your GUI client". preview.21's `rex hosts --help` says
"Your home keeps your hosts, so every device that follows the same home sees the same
list." Not tested.
