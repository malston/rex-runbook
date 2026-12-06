# 4. Run a test or server in a pane and check its result

For a command that finishes, `--wait` makes `rex` exit with the command's own status:

```sh
rex run -s "$REX_SESSION" -c "$project_dir" --label Tests --keep-open --focus=false --json --wait -- npm test
echo "tests exited $?"
```

Verified on rex 0.1.0-preview.21, 2026-11-19: `-- sh -c 'exit 3'` returned 3 with
`Error: exit status 3` on stderr, and `-- true` returned 0.

`--keep-open` leaves the pane up after it exits so the output can be read. That suits
a command that finishes, like tests. Close the pane when you are done with it.

The command runs with your login shell's environment but not your `~/.zshrc`. If a
program is on `PATH` only through `.zshrc`, add `--interactive`, which per the
[CLI reference](https://www.superlogical.com/rex/docs/reference/cli.md) reads "that
configuration too". Present in preview.21's `run --help`; not exercised.

## Long jobs: start now, wait later

```sh
test_block=$(rex run -s "$REX_SESSION" --label Tests --keep-open --focus=false --json -- npm test \
  | jq -er '.block_ids[0]')
# ... other work ...
rex wait -s "$REX_SESSION" "$test_block" --for 10m || echo "failed or timed out"
rex block call -s "$REX_SESSION" -b "$test_block" process | jq '.last_exit'
```

A timed-out `rex wait` exits 1, verified, exactly like a command that failed with 1.
Use `process` to tell them apart: `last_exit` is `null` while the program still runs.

## Waiting for a server to be ready

There is no `wait-output`, but the `ports` block method lists the TCP ports that
programs in a pane listen on. Start the server from a shell pane, then poll until a
port shows up:

```sh
srv=$(rex window new -s "$REX_SESSION" Server -c "$project_dir" --focus=false --json \
  | jq -er '.block_ids[0]')
rex send -s "$REX_SESSION" -b "$srv" 'npm run dev' && rex send-key -s "$REX_SESSION" -b "$srv" enter
until port=$(rex block call -s "$REX_SESSION" -b "$srv" ports | jq -er '.ports[0].port'); do sleep 1; done
curl -s "http://127.0.0.1:$port/" >/dev/null && echo "up on $port"
```

Verified on rex 0.1.0-preview.21, 2026-11-27, with `python3 -m http.server` in place
of `npm run dev`. `ports` returned:

```json
{"status":"ok","ports":[{"port":60357,"address":"127.0.0.1","protocol":"tcp","first_seen_at":"2026-11-27T14:38:01Z","pid":70389}],"processes":[...]}
```

An empty `ports` list means nothing is listening yet. One read taken two seconds
after start was still empty; the next was not. The method's description says
`status` is `partial` "when some processes couldn't be looked at, so a port missing
from a partial reply may still be open". To react to changes instead of polling,
follow the `ports_changed` event (not tried here).

**Start it from a shell, not as the pane's program.** If the pane's own program is
the server, stopping it with Control-C closes the pane, or with `--keep-open` leaves
a pane that "runs nothing and accepts no input" (preview.25's agent guide). Verified
on preview.21: after Control-C, a `--keep-open` pane reported `last_exit` with no
foreground process, and text sent to it never appeared. From a shell, Control-C
returned to the prompt with the output on screen, ready to start again. The block
above was run as written, 2026-11-27.

For a server that logs a ready line but listens late, poll the screen instead:
`until rex capture -s "$REX_SESSION" -b "$srv" --trim | grep -q 'ready'; do sleep 1; done`.

To open it from another machine, see `rex forward open` in recipe 6.

## Reading output

```sh
rex capture -s "$REX_SESSION" -b "$test_block" --trim --unwrap | tail -n 100
```

| Option          | Does                         |
| --------------- | ---------------------------- |
| `--trim`        | Removes trailing blank lines |
| `--unwrap`      | Joins soft-wrapped lines     |
| `--format html` | Keeps colors and styling     |
| `--format vt`   | Keeps control sequences      |

`capture` returns the whole scrollback, about 64 MiB, roughly 100,000 lines at 80
columns. Older lines are dropped silently. Redirect huge output to a file.

## Stop it

```sh
rex send-key -s "$REX_SESSION" -b "$srv" ctrl+c
rex block close -s "$REX_SESSION" "$srv"
```
