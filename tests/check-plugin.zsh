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
cat > "$work/stub/fzf" <<'STUBFZF'
#!/bin/sh
# Behaves like a user who presses enter on the first candidate, or escape when
# STUB_ESC is set.
if [ "$1" = "--version" ]; then echo 1.0.0; exit 0; fi
if [ -n "$STUB_ESC" ]; then exit 130; fi
exec /usr/bin/head -n 1
STUBFZF
chmod +x "$work/stub/fzf"
export PATH="$work/stub:$PATH"
export TMPDIR="$work"

check "plugin parses" "zsh -n $plugin"
source "$plugin"
check "widget is registered" "(( \$+widgets[tab-completion] ))"
check "^I is bound to the widget" "[[ \"\$(bindkey ^I)\" == *tab-completion* ]]"
__tab_fzf_bindings > /dev/null
check "fzf version probe is cached" "[[ -n \$__tab_fzf_key_bindings ]]"
check "depth-1 candidates are filtered" "[[ \"\$(__pre_gen_subdir_res $work/tree --type\ d al al)\" == alpha ]]"

res=$( __get_fd_result "echo my\ dir\ with\ space" "" )
check "spaces in the path are escaped ($res)" "[[ \"$res\" == \"my\\\\ dir\\\\ with\\\\ space\" ]]"

export STUB_ESC=1
res=$( __get_fd_result "echo alpha" "" )
esc_rc=$?
unset STUB_ESC
check "escape key code reaches the caller (rc=$esc_rc)" "(( \$esc_rc == 130 ))"

# the walk keeps producing for 3 more seconds after the first result; the widget
# must complete the path right away instead of waiting for the walk to finish
# the path modifiers must keep behaving like dirname/basename, they replace the
# two subprocesses that used to run on every tab press
parity_ok=1
for p in ../ .. ../.. ../x a a/ ./ . doc/test doc/test/ - -- -x a// a//b doc/dafadfa/ ~/ ~//; do
  [[ "${p:h}" == "$(dirname -- "$p")" ]] || parity_ok=0
  [[ "${p:t}" == "$(basename -- "$p")" ]] || parity_ok=0
done
check "path modifiers match dirname/basename" "(( parity_ok == 1 ))"

zmodload zsh/datetime
t0=$EPOCHREALTIME
res=$( __get_fd_result "echo alpha; sleep 3; echo beta" "" )
t1=$EPOCHREALTIME
latency=$(( t1 - t0 ))
check "selection survives the walk" "[[ \"$res\" == alpha ]]"
check "post-selection latency under 0.5s (got ${latency}s)" "(( latency < 0.5 ))"
left=$(print -n -- "$work"/tab-to-find*(N))
check "no fifo is left behind" "[[ -z \"$left\" ]]"

cap_default="head -n 50000"
check "candidate list is capped" "[[ \"\$(__gen_fd_cmd $work/tree --type\ d \"\" \"\")\" == *\"\$cap_default\"* ]]"
tab_to_find_max_results=7
cap_small="head -n 7"
check "candidate cap is configurable" "[[ \"\$(__gen_fd_cmd $work/tree --type\ d \"\" \"\")\" == *\"\$cap_small\"* ]]"

finish
