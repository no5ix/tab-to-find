#!/usr/bin/env zsh
# End-to-end check of the tab widget in a real (interactive, zle, job-control)
# zsh session driven through a pty: zsh tests/widget-zpty.zsh
#
# A stub fzf picks the first candidate, which is what pressing enter does. The
# widget must finish promptly, write the path into the buffer, and leave no fd
# process behind. A plain Zsh session is not macOS Terminal.app, so this test
# covers the plugin side of the post-selection stall, not the Terminal.app
# repaint; see AGENTS.md.

zmodload zsh/zpty
zmodload zsh/datetime

typeset -i fails=0
ok() { print -r -- "ok   - $1"; }
bad() { print -r -- "FAIL - $1"; (( fails++ )); }

repo="${0:A:h:h}"
export PLUGIN="$repo/tab-to-find.plugin.zsh"
work="${TMPDIR:-/tmp}/tab-to-find-widget.$$"
export TREE="$work/tree"
export RESULT="$work/result.txt"
mkdir -p "$work/stub" "$TREE/zzz-alpha" "$TREE/zzz-beta" "$TREE/other"
for i in {1..120}; do mkdir -p "$TREE/filler$i/sub"; done
# A big flat directory makes the recursive walk outlive the selection, which is
# the situation that used to freeze the command line after pressing enter.
mkdir -p "$TREE/big"
for i in {1..10}; do
  ( cd "$TREE/big" && print -l "f$i-"_{1..2000} | xargs touch )
done
finish() { zpty -d ttf 2>/dev/null; command rm -rf "$work"; (( fails > 0 )) && { print -r -- "$fails check(s) failed"; exit 1; }; print -r -- "all checks passed"; exit 0; }

cat > "$work/stub/fzf" <<'STUBFZF'
#!/bin/sh
# Behaves like a user who presses enter on the first candidate that matches the
# query fzf was started with (--query zz).
if [ "$1" = "--version" ]; then echo 1.0.0; exit 0; fi
q=""
while [ $# -gt 0 ]; do
  case "$1" in
    --query) shift; q="$1";;
  esac
  shift
done
if [ -n "$q" ]; then exec /usr/bin/grep -m1 -- "$q"; fi
exec /usr/bin/head -n 1
STUBFZF
chmod +x "$work/stub/fzf"
export PATH="$work/stub:$PATH"

cat > "$work/session.zsh" <<'SESSION'
source "$PLUGIN"
zmodload zsh/datetime
PROMPT='%n%>'  
ttf-run() {
  local t0=$EPOCHREALTIME
  LBUFFER="cd $TREE/zz"
  tab-completion
  local t1=$EPOCHREALTIME
  print -r -- "LATENCY=$(( t1 - t0 )) BUFFER=[$LBUFFER]" >>! "$RESULT"
  zle redisplay
}
zle -N ttf-run
bindkey '^X' ttf-run
print -r -- READY >>! "$RESULT"
SESSION

# wait for a file pattern without forking (zsh reads the file itself)
await() {
  local want="$1" limit="$2" t0=$EPOCHREALTIME now chunk
  while (( EPOCHREALTIME - t0 < limit )); do
    chunk=""
    zpty -r ttf chunk 2>/dev/null      # keep the pty from filling up
    PTY_OUT+="$chunk"
    if [[ -r "$RESULT" && "$(cat "$RESULT" 2>/dev/null)" == *"$want"* ]]; then return 0; fi
    sleep 0.05
  done
  return 1
}

typeset PTY_OUT=''

zmodload zsh/datetime
# How long the walk takes on its own: the widget must beat it, otherwise the
# command line waits for fd (that was the bug).
t0=$EPOCHREALTIME
fd . "$TREE" --follow --no-ignore-vcs --exclude .git --exclude .svn --type d 2>/dev/null >/dev/null
t1=$EPOCHREALTIME
walk=$(( t1 - t0 ))
print -r -- "      full fd walk: ${walk}s"

zpty ttf zsh -f
sleep 0.5
zpty -w ttf "source $work/session.zsh"$'\n'
if await READY 15; then ok "interactive session is ready"; else bad "interactive session never started"; zpty -r ttf dbg; print -r -- "      pty: [$dbg]"; finish; fi

zpty -w ttf $'\C-x'
if ! await LATENCY 20; then bad "the widget never returned"; finish; fi

log="$(cat "$RESULT")"
latency="${${${(f)log}[(-1)]}#LATENCY=}"
latency="${latency%% *}"
buffer="${${${(f)log}[(-1)]}##*BUFFER=}"
print -r -- "      latency=${latency}s buffer=$buffer"

if (( latency < 1.0 )); then ok "widget returned in ${latency}s (< 1.0s)"; else bad "widget took ${latency}s to complete the path"; fi

if (( walk > 0.3 )); then
  if (( latency < walk )); then ok "path completed before the walk finished (${latency}s < ${walk}s)"; else bad "path waited for the walk (${latency}s >= ${walk}s)"; fi
else
  ok "walk-vs-selection check skipped (walk only took ${walk}s)"
fi

expected="cd $TREE/zzz-alpha/"
if [[ "$buffer" == "[$expected]" ]]; then ok "buffer holds the selected path"; else bad "buffer is $buffer, expected [$expected]"; fi

sleep 0.6
sleep 0.6
if [[ "$PTY_OUT" == *(terminated|suspended|Stopped|\[1\])* ]]; then
  bad "job control noise reached the prompt: [$PTY_OUT]"
else
  ok "no background job noise in the terminal"
fi

left="$(ps -eo command | grep -c "[f]d . $TREE")"
if (( ${left:-0} == 0 )); then ok "the fd walk is gone after the selection"; else bad "$left fd process(es) still walking after the selection"; fi

zpty -w ttf $'exit\n'
await QUIT 5
finish
