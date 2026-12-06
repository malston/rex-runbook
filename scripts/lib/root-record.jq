# root_record($st; $pr): a terminal's root program-status record, with a
# liveness check on its owner. Used by rex-agents.sh and rex-agent-wait.sh.
#
#   $st  the result of `rex block call ... program_status`
#   $pr  the result of `rex block call ... process`, or {} if that call failed
#
# Returns the root record (the first record when there is no root), or null.
# Adds `alive`: true when the owner is the foreground process or one of its
# ancestors, false when it is neither, null when unknown (no owner recorded, or
# no process data).
#
# When alive is false and the state is idle, working or blocked, the state
# becomes "stale". done and error keep their state, because the spec says they
# survive process exit; callers that type into a pane must check alive as well.
#
# Why: a program that crashes cannot clear its record. After `kill -9` of Claude
# Code in a shell pane, the pane kept `idle` from the dead process while zsh sat
# at the prompt, so a prompt typed there would run as a shell command. The API
# says to compare the owner's pid and name, because the system reuses pids.
#
# The two calls are not atomic. A program that exits between them reads as
# not alive for one poll, so callers that act on "stale" should read twice.
def root_record($st; $pr):
  ($st.records | (map(select(.id == null)) + .)[0]) as $r
  | if $r == null then null
    else
      ([$pr.foreground // empty] + ($pr.ancestors // [])) as $procs
      | (if ($r.owner // null) == null or ($procs | length) == 0 then null
         else ($procs | any(.pid == $r.owner.pid and .name == $r.owner.name))
         end) as $alive
      | $r + {alive: $alive}
      | if $alive == false and (.state | IN("idle", "working", "blocked"))
        then .state = "stale" else . end
    end;
