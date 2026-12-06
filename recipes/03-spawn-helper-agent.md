# 3. Have one agent create and supervise another

From inside a Rex pane, open a second Claude Code beside yourself without taking
focus, then drive it with recipe 1.

```sh
created=$(rex split -s "$REX_SESSION" -b "$REX_BLOCK" --split=right --ratio 40 \
  --label helper --focus=false -c "$project_dir" --json -- claude)
helper=$(printf '%s' "$created" | jq -er '.block_ids[0]')

scripts/rex-agent-wait.sh -s "$REX_SESSION" "$helper" --timeout 60   # wait for startup
scripts/rex-agent-wait.sh -s "$REX_SESSION" "$helper" --timeout 600 "review the diff in this repo"
```

Verified on rex 0.1.0-preview.21, 2026-11-19: the block above run as written, with
`REX_SESSION` and `REX_BLOCK` pointed at a scratch pane and `-- claude --model haiku`.
The startup wait returned `idle` in 1.5s; the prompt returned `done`.

## What happens at startup

A pane that was just created may not have reported yet. Without a prompt,
`rex-agent-wait.sh` keeps polling until the first report or `--timeout`.

In a folder not yet trusted, the first report was `blocked/permission` with `msg`
`trust this folder`, and `rex-agent-wait.sh` returns exit 3. Answer it (recipe 1,
"Answering a dialog") and the agent reports `idle`. In a trusted folder the first
report was `idle`. Both verified.

## Rules

- **Never send to `$REX_BLOCK`.** That is your own pane; the text lands in your own
  prompt. `rex-agent-wait.sh` refuses it.
- **`--focus=false` keeps the user where they are.** New panes take focus otherwise.
- **`-c` must exist.** A missing directory starts the pane in `$HOME` without an error.
- **Save the ID.** `.block_ids[0]` is the new pane; `.anchor_id` is the pane you split.
- **Close what you opened, only that.** `rex block close -s "$REX_SESSION" "$helper"`.

## Command shape

```text
rex split [-s SESSION] [-b BLOCK] [--split right|left|above|below] [--ratio 1-99]
          [--label TEXT] [--focus=false] [-c DIR] [--keep-open] [--wait] [--json] [-- COMMAND...]
```

The command after `--` runs with your login shell's environment, but is not parsed
by a shell. Use `-- sh -c '...'` for pipes or `&&`.
