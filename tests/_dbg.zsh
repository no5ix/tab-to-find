ex() { print -r -- "  [dbg] exists=$(test -d "$work" && echo Y || echo N) ls=[$(ls -a "$work" 2>&1 | tr "\n" " ")]"; }
#!/usr/bin/env zsh
# Regression checks for tab-to-find.  Run: zsh tests/check-plugin.zsh
#
# The stub fzf behaves like a user who presses enter on the first candidate, so
# the post-selection latency of the widget can be measured without a terminal.
# The key check is the last one below: the fd walk keeps running long after the
# selection, and completing the path must not wait for it.

typeset -i fails=0
ok() { print -r -- "ok   - $1"; }
bad() { print -r -- "FAIL - $1"; (( fails++ )); }
check() {
  local desc="$1" expr="$2"
  if eval "$expr"; then ok "$desc"; else bad "$desc  [$expr]"; fi
}

repo="${0:A:h:h}"
plugin="$repo/tab-to-find.plugin.zsh"
work="${TMPDIR:-/tmp}/tab-to-find-tests.$$"
finish() { command rm -rf "$work"; (( fails > 0 )) && { print -r -- "$fails check(s) failed"; exit 1; }; print -r -- "all checks passed"; exit 0; }
mkdir -p "$work/stub" "$work/tree/alpha" "$work/tree/beta"

# NOTE: do not use an EXIT trap for the cleanup - zsh runs EXIT traps in the
# command substitution subshells the plugin creates, which wipes the work dir
# while the tests are still running.
cat > "$work/stub/fzf" <<STUBFZF
#!/bin/sh
# pick the first candidate (press enter), or exit 130 for the escape key
if [ "$1" = "--version" ]; then echo 1.0.0; exit 0; fi
if [ "$1" = "--rc" ]; then exit 130; fi
exec /usr/bin/head -n 1
STUBFZF
chmod +x "$work/stub/fzf"
export PATH="$work/stub:$PATH"
export TMPDIR="$work"

check "plugin parses" "zsh -n $plugin"
ex
source "$plugin"
ex
check "widget is registered" "(( \$+widgets[tab-completion] ))"
ex
check "^I is bound to the widget" "[[ \"\$(bindkey ^I)\" == *tab-completion* ]]"
ex
__tab_fzf_bindings > /dev/null
ex
check "fzf version probe is cached" "[[ -n \$__tab_fzf_key_bindings ]]"
ex
check "depth-1 candidates are filtered" "[[ \"\$(__pre_gen_subdir_res $work/tree --type\ d al al)\" == alpha ]]"
ex

res=$( __get_fd_result "echo my\ dir\ with\ space" "" )
ex
check "spaces in the path are escaped ($res)" "[[ \"$res\" == \"my\\\\ dir\\\\ with\\\\ space\" ]]"
ex

check "fzf selection code is returned" "$work/stub/fzf --rc"
ex

# the walk keeps producing for 3 more seconds after the first result; the widget
# must complete the path right away instead of waiting for the walk to finish
zmodload zsh/datetime
t0=$EPOCHREALTIME
res=$( __get_fd_result "echo alpha; sleep 3; echo beta" "" )
ex
t1=$EPOCHREALTIME
latency=$(( t1 - t0 ))
check "selection survives the walk" "[[ \"$res\" == alpha ]]"
ex
check "post-selection latency under 0.5s (got ${latency}s)" "(( latency < 0.5 ))"
ex
check "no fifo is left behind" "(( $(ls \"$work\" | grep -c ^tab-to-find) == 0 ))"
ex

cap_default="head -n 50000"
check "candidate list is capped" "[[ \"\$(__gen_fd_cmd $work/tree --type\ d \"\" \"\")\" == *\"\$cap_default\"* ]]"
ex
tab_to_find_max_results=7
cap_small="head -n 7"
check "candidate cap is configurable" "[[ \"\$(__gen_fd_cmd $work/tree --type\ d \"\" \"\")\" == *\"\$cap_small\"* ]]"
ex

finish
