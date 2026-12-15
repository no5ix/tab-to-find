# AGENTS.md

Guidance for AI agents working in this repository.

## What this project is

`tab-to-find` is a single-file Zsh plugin (`tab-to-find.plugin.zsh`) that binds Tab
(`^I`) to a ZLE widget. The widget derives a search root and a search term from the
command line, generates candidates with `fd`, lets the user pick one with `fzf`, and
writes the chosen path into `LBUFFER`. Runtime dependencies: `fd`, `fzf`, Zsh.

Call chain: `tab-completion` (widget) -> `_tab_complete` -> `__pre_gen_subdir_res`
(one-level candidates, fast single-match path) or `__gen_fd_cmd` + `__get_fd_result`
(recursive candidates through fzf) -> the selected path is assembled into `LBUFFER`.

## Behaviour that must stay stable

- A trailing `//` switches to one-level **directories**, including hidden and
  git-ignored entries. A trailing `..` switches to one-level **files and symlinks**,
  including hidden and ignored entries. Plain searches follow fd defaults plus
  `--no-ignore-vcs`, so gitignore-ignored entries are searched and hidden ones are not.
- `type_arg` depends on the command: directory commands (`cd`, `ls`, `ll`, `l`,
  `mkdir`, `rmdir`) search directories, file commands (`cat`, `vim`, `head`, ...) search
  files, everything else (`cp`, `mv`, `rm`, ...) searches both. Unknown commands fall
  through to the default Zsh completion.
- `..`, `../`, `~`, `~/`, `-`, `--` prefixes produce an empty search term (`seg`).
- A trailing `/` is appended for directories, the home directory is displayed as `~`,
  and paths with spaces must survive quoting (`${(q)}`).
- Single-match searches complete without opening fzf; that path repaints with
  `zle redisplay` plus the user hook `zle-line-init`.

## Performance rules (this is where the bugs live)

- The widget runs on every Tab press. Do not add subprocesses to it: use `${#dir}`
  (not `echo | wc -c`), `${path:h}` / `${path:t}` (not `dirname` / `basename`),
  `${#array[@]}` with `${(f)}` (not `wc -l`), `${=var}` (not `echo $var`), and
  `zf_rm` from `zsh/files` when available. `__tab_fzf_bindings` caches the
  `fzf --version` probe for the whole session; keep the cache warm in a
  non-subshell context (`_tab_complete`), because `__get_fd_result` runs inside a
  command substitution and its assignments are thrown away.
- `__get_fd_result` deliberately does not use a plain `fd | fzf | while read`
  pipeline. The shell waits for every pipeline stage, so the recursive `fd` walk has to
  finish before `LBUFFER` is updated; with a quiet walk that is the reported 2-5 second
  freeze of macOS Terminal.app after pressing enter in fzf. The walk therefore writes
  into a fifo and is killed (`__tab_stop_fd_gen`) as soon as fzf returns. Keep the fifo
  name unique (`$$` + `$sysparams[pid]`), keep the plain pipeline as the fallback when
  `mkfifo` fails, and never block on stdin: the generator runs with `< /dev/null`.
- `tab_to_find_max_results` caps the candidate stream (default 50000). It exists so a
  recursive `fd --follow` from `$HOME` cannot make fzf eat all the memory; do not remove
  the cap without measuring.
- Repainting uses `zle redisplay` instead of `zle reset-prompt` so the prompt hooks are
  not re-run after a selection. Users can opt back in with
  `__tab_to_find_repaint=reset-prompt`.

## Tests

```sh
zsh tests/check-plugin.zsh    # fast unit checks, no terminal needed
zsh tests/widget-zpty.zsh     # widget end to end in an interactive zsh on a pty
```

- `tests/check-plugin.zsh` is the regression guard for the stall: a generator that
  emits one line and then sleeps 3 seconds must not delay the selection by more than
  0.5s. On the pre-fix code it measures about 3s.
- Both tests drive fzf with a stub (`head -n 1` / `grep -m1`) that behaves like a user
  pressing enter on the first candidate. Keep the stub heredocs quoted so the shell in
  the stub keeps its own `$1`.
- Zsh gotchas these tests rely on:
  - an `EXIT` trap also fires inside command-substitution subshells, so clean up
    explicitly instead of trapping (the plugin forks a lot);
  - the pty must be drained continuously (`zpty -r`) or the inner zsh blocks and the
    keystrokes are lost;
  - `TMPDIR` on macOS ends with a `/` - strip it before building paths;
  - `ps ... | grep` matches its own command line, use the bracket trick.
- A plain Zsh session is not macOS Terminal.app. Never claim a Terminal.app latency
  fix is verified from CI; say what was measured where.

## Known issues (not fixed here, deliberately)

- `cd ~` and `cd ..` followed by tab produce a mangled path: the `cut -b <offset>` in
  `__gen_fd_cmd` is off by one/two for the `~` and `..` search roots. Reproducible on
  `main` and on the fix branch; fixing it changes path-assembly behaviour, so do it as
  a separate, tested change.
- Terminal.app repaint cost after a TUI closes cannot be measured headless; the fifo fix
  removes the plugin-side stall, the repaint cost belongs to the terminal.

## Change workflow

- Branch from `main`, keep the plugin a single file, keep diffs small and explain the
  zsh mechanics in comments next to the code.
- Commits `b71845f` / `cbbc713` (and their reverts `590ec86` / `30bdb5f`) are previous
  attempts at this stall. Do not cherry-pick them blindly: the second one abandoned
  Terminal.app support and rewrote the plugin. Re-measure instead.
- Update the README (English and Chinese sections stay in sync) when behaviour, options
  or installation change.
- Run both test files before declaring work done; `zsh -n tab-to-find.plugin.zsh` is the
  bare minimum syntax check.
