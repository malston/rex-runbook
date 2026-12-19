# 6. Drive agents on another machine

A host is another machine running a Rex server. With `-S HOST`, every command in this
runbook runs there instead, and the agents keep running when this Mac disconnects.
The [exe.dev post](https://blog.exe.dev/rex) ("Rex-on-exe") makes the case for it:
VMs isolate agents and let them run in parallel. The three commands quoted from that
post below were checked against the page.

**Connecting is tested; running work is not.** On 2026-12-18 this Mac (preview.25)
reached another Mac (preview.21) over SSH and over Tailscale. `rex hosts add`, `edit`,
`remove` and `check` were run, and so were `ls`, `whoami` and `server status` with `-S`.
Installing Rex on a host, starting agents there, and port forwarding are not exercised.
Those parts are from the installed `--help`, the agent guide (`rex skill show`), and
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
the SSH user's personal server or starts it if none is running." The docs want `rex` on
the `PATH` that ssh sessions get, or in `~/.local/bin`. The Mac tested here had neither,
only Rex.app with its server already running, and `ssh://devbox` still connected.

To name the socket yourself, percent-encode the spaces. This is the default path on a Mac:

```sh
rex hosts add devbox 'ssh://devbox/Users/you/Library/Application%20Support/rex/server.sock'
```

`HOST` can be an alias from `~/.ssh/config`. Rex runs ssh with `BatchMode=yes`, so ssh
cannot prompt. Run `ssh devbox` once yourself to accept a new host key, and add a
passphrase-protected key to ssh-agent.

## Reach a host over Tailscale

Run `rex server status` on the host and copy its `https:` address. Then, on this Mac:

```sh
rex hosts add devbox https://devbox-rex.<tailnet>.ts.net
rex hosts check
```

- **Install Tailscale on the Mac you connect from.** Rex's built-in Tailscale was running
  here, but the CLI still failed with `no such host`, and `rex hosts check` said
  `name does not resolve`. Both worked once Tailscale itself was installed and signed in.
- **Check that the address is not your own.** Each server has its own `*-rex` name.
  `rex whoami --json` shows this Mac's under `.tailscale.dns_name`. Adding that one makes
  a host that points back at this Mac.
- **Check who can connect.** `.tailscale.allow_tailnet_members` in the same output is
  `false` when only the node's owner is admitted. `true` admits any caller the tailnet
  lets through. To close that, see
  [Stop serving Rex on the tailnet](#stop-serving-rex-on-the-tailnet).

## Give a host both addresses

`rex hosts add LABEL ENDPOINT...` takes several endpoints. `rex hosts edit` replaces them
all, so pass every one you want to keep:

```sh
rex hosts edit devbox --endpoint ssh://devbox --endpoint https://devbox-rex.<tailnet>.ts.net
```

`rex -S devbox server status` shows the endpoint in use. The help says endpoints are tried
"in turn", but the listed order did not decide it on preview.25:

- **A direct address beats SSH.** With SSH listed first and both reachable, Rex used the
  Tailscale address. The agent guide says the same: "A direct Rex connection is preferred
  if it is available, otherwise SSH is a great fallback."
- **The last address that worked seems to go first.** Between two `ssh://` addresses, Rex
  kept using the one it had connected through before.
- **A dead address can use up the whole time limit.** With an address that never answers
  first, Rex reported both as `timed out`, at 10 seconds and again with `--timeout 30s`.
  Set `ConnectTimeout` in `~/.ssh/config` so ssh gives up sooner. With 3 seconds, Rex
  reached the second address in 3.6 seconds, and in 0.5 the next time.

## Stop serving Rex on the tailnet

Do this when a host no longer needs to be open to your tailnet, for example after a
workshop. You keep access through SSH, which can itself run over Tailscale. Tested
2026-12-19 with the host on preview.21: its 20 sessions kept running.

A server signed in with an ACL tag cannot simply go back to owner-only access. Remote
Access says a tagged device "has no owner, so it needs one of these options to let anyone
in." Turn the node off instead.

1. Add two ssh aliases on the Mac you connect from, one for each network. The second uses
   the host's own Tailscale name, not its `*-rex` name, so the Tailscale app must be
   running on both machines and the host must allow SSH logins.

   ```text
   Host devbox
     HostName 192.0.2.10
     ConnectTimeout 3

   # Same machine over Tailscale. HostKeyAlias reuses its known host key.
   Host devbox-ts
     HostName devbox.<tailnet>.ts.net
     HostKeyAlias 192.0.2.10
     ConnectTimeout 3
   ```

2. Point the Rex host at both, and check each one. Do not go on until both answer.

   ```sh
   rex hosts edit devbox --endpoint ssh://devbox --endpoint ssh://devbox-ts
   rex -S ssh://devbox server status
   rex -S ssh://devbox-ts server status
   ```

3. Turn the node off on the host itself. With `-S`, Rex refuses: `operation requires a
   local Unix server endpoint`. This is the path on a Mac; on Linux, use `rex`.

   ```sh
   ssh devbox '"$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex" server tailscale off'
   ```

4. Check the result. `server status` should say `tailscale: disabled` with the same
   session count, and the old address should time out.

   ```sh
   rex -S devbox server status
   rex -S https://devbox-rex.<tailnet>.ts.net server status
   ```

- **It stays off after a restart** unless the server starts with `--tailscale`. The help
  says "a restarted server returns to its start flags". Not tested with a restart.
- **Other devices lose the `*-rex` address.** That includes Rex on a phone, if it connects
  that way.
- **To undo it,** run `server tailscale on` on the host the same way. `off` keeps the
  saved login. A tagged server also needs `--allow-tailnet-members`. Not tested.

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

**The app and the CLI share one host list, and the app can undo a removal.** Remote Access
says "`rex hosts` today is CLI-only. It doesn't sync to your GUI client". On preview.25
that is out of date: the server log shows Rex.app reading and writing the same list. A
host the app had saved came back within a second of `rex hosts remove`, written by the
app. Remove such a host in the app. The one host added with the CLI stayed removed.
