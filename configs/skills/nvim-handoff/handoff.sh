#!/usr/bin/env bash
# Hand one file edit to the user in Neovim: put the change in the buffer, unsaved, wait
# for them to save it, close what was opened. Drives only the Neovim in the agent's own
# Rex tab (through nvim-find's find.sh).
#   handoff.sh put FILE NEW      open Neovim if needed; load NEW (the intended full text
#                                of FILE) into FILE's buffer, unsaved, cursor on the first
#                                changed line. Prints SOCKET<TAB>BLOCK<TAB>OPENED (1 if we
#                                opened that Neovim, 0 if it was already there).
#   handoff.sh wait FILE NEW SOCKET [SECONDS]   block until FILE holds NEW.
#                                exit 0 saved as intended, 3 Neovim quit without saving,
#                                5 saved but differs from NEW, 4 timed out (default 600).
#   handoff.sh done FILE SOCKET BLOCK OPENED    close what put opened: the whole pane if
#                                OPENED is 1, otherwise only FILE's buffer.
#   handoff.sh edit FILE NEW [SECONDS]   put, wait and done in one call (for agents that
#                                can't wait in the background). Same exit codes as wait.
#   handoff.sh secret FILE KEY...        open a fresh Neovim with no swap, undo or shada
#                                files on FILE (a git-ignored env file, made 0600), add an
#                                empty KEY= line for each missing KEY, cursor on the first
#                                empty one; wait for the save, report which KEYs have a
#                                value (never the values), close the pane. Exit 0 all set,
#                                3 quit without saving, 4 timed out (pane left open),
#                                7 FILE isn't git-ignored, 8 saved with some KEYs empty.
#                                SECRET_WAIT sets the wait in seconds (default 590).
# Exit 1 from put: no Neovim and could not open one; 6: the user has unsaved edits or is
# mid-edit, so nothing was touched.
set -euo pipefail

# nvim-find sits next to this skill (Claude: ~/.claude/skills, Pi: ~/.pi/agent/skills).
find=$(dirname "$0")/../nvim-find/find.sh
[ -x "$find" ] || find=~/.claude/skills/nvim-find/find.sh
abs() { case "$1" in /*) printf %s "$1" ;; *) printf %s "$PWD/$1" ;; esac; }
mt() { stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || echo 0; }
cmd=${1:?put|wait|done}
shift

case "$cmd" in
put)
  file=$(abs "$1") new=$(abs "$2")
  dir=$(git -C "$(dirname "$file")" rev-parse --show-toplevel 2>/dev/null || dirname "$file")
  opened=0
  if ! hit=$("$find" "$dir" 2>/dev/null); then
    hit=$("$find" "$dir" --open)
    opened=1
  fi
  IFS=$'\t' read -r s b _ <<<"$hit"
  st=$(nvim --server "$s" --remote-expr 'mode() . " " . &modified')
  if [ "$st" != "n 0" ]; then
    echo "Neovim is busy ($st): not touching it" >&2
    exit 6
  fi
  q() { printf '%s' "$1" | sed "s/'/''/g"; }
  nvim --server "$s" --remote-send '<C-\><C-n>:checktime<CR>' >/dev/null
  nvim --server "$s" --remote-expr "luaeval('(function(a)
    vim.cmd(\"edit \" .. vim.fn.fnameescape(a[1]))
    local old = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    local new = vim.fn.readfile(a[2])
    local n = 1
    while n <= #new and n <= #old and new[n] == old[n] do n = n + 1 end
    vim.api.nvim_buf_set_lines(0, 0, -1, false, new)
    vim.api.nvim_win_set_cursor(0, { math.max(1, math.min(n, #new)), 0 })
    vim.cmd(\"normal! zz\")
    return n
  end)(_A)', ['$(q "$file")', '$(q "$new")'])" >/dev/null
  printf '%s\t%s\t%s\n' "$s" "$b" "$opened"
  ;;
wait)
  file=$(abs "$1") new=$(abs "$2") s=$3 limit=${4:-600}
  before=$(mt "$file")
  end=$((SECONDS + limit))
  while [ "$SECONDS" -lt "$end" ]; do
    if cmp -s "$file" "$new"; then exit 0; fi
    now=$(mt "$file")
    [ "$now" != "$before" ] && exit 5
    nvim --server "$s" --remote-expr 1 >/dev/null 2>&1 || exit 3
    sleep 0.5
  done
  exit 4
  ;;
done)
  file=$(abs "$1") s=$2 b=$3 opened=$4
  if [ "$opened" = 1 ]; then
    rex block close "$b"
  elif nvim --server "$s" --remote-expr 1 >/dev/null 2>&1; then
    nvim --server "$s" --remote-send '<C-\><C-n>:silent! bdelete! '"$(printf '%s' "$file" | sed 's/ /\\ /g')"'<CR>' >/dev/null
  fi
  ;;
edit)
  file=$1 new=$2 limit=${3:-590}
  hit=$("$0" put "$file" "$new") || exit $?
  IFS=$'\t' read -r s b opened <<<"$hit"
  echo "In Neovim, unsaved: $(basename "$file"). Waiting for :w (or quit to decline)." >&2
  rc=0
  "$0" wait "$file" "$new" "$s" "$limit" || rc=$?
  case $rc in
  0) echo "saved as intended" ;;
  3) echo "declined: Neovim quit without saving"; exit 3 ;;
  5) echo "saved, but it differs from the proposed text: read the file" ;;
  4) printf 'timed out; still open. Later: %s done %s %s %s %s\n' "$0" "$file" "$s" "$b" "$opened"; exit 4 ;;
  esac
  "$0" done "$file" "$s" "$b" "$opened"
  exit "$rc"
  ;;
secret)
  file=$(abs "$1"); shift
  [ $# -gt 0 ] || { echo "usage: handoff.sh secret FILE KEY..." >&2; exit 2; }
  [ -n "${REX_BLOCK:-}" ] || { echo "not in a Rex pane (no REX_BLOCK)" >&2; exit 1; }
  dir=$(dirname "$file")
  mkdir -p "$dir"
  if git -C "$dir" rev-parse --show-toplevel >/dev/null 2>&1 && ! git -C "$dir" check-ignore -q "$file"; then
    echo "$file is not git-ignored: add it to .gitignore first" >&2
    exit 7
  fi
  [ -e "$file" ] || : >"$file"
  chmod 600 "$file"
  has() { grep -Eq "^(export )?$1=" "$file"; }
  set_() { grep -Eq "^(export )?$1=[^[:space:]]" "$file"; }
  for k in "$@"; do
    has "$k" && continue
    [ -s "$file" ] && [ -n "$(tail -c1 "$file")" ] && echo >>"$file"
    echo "$k=" >>"$file"
  done
  n=0
  for k in "$@"; do
    set_ "$k" && continue
    n=$(grep -En "^(export )?$k=" "$file" | head -1 | cut -d: -f1)
    break
  done
  base="${TMPDIR:-/tmp}"; base="${base%/}/nvim.$USER/rex"; mkdir -p "$base"
  s="$base/secret-$$.0"
  # -n: no swap file; -i NONE: no shada (registers, history); no undo file either.
  b=$(rex split -b "$REX_BLOCK" --split=below --ratio 40 --label secrets -c "$dir" -- \
    nvim -n -i NONE -c 'set noundofile nobackup nowritebackup' --listen "$s" "$file")
  b=$(grep -o 'block:[^[:space:]]*' <<<"$b" | head -1)
  for _ in $(seq 20); do nvim --server "$s" --remote-expr 1 >/dev/null 2>&1 && break; sleep 0.3; done
  if [ "$n" -gt 0 ]; then
    nvim --server "$s" --remote-send "<C-\\><C-n>:${n}<CR>A" >/dev/null
  fi
  echo "Neovim open on $(basename "$file"): fill in $*, then :w." >&2
  before=$(mt "$file") end=$((SECONDS + ${SECRET_WAIT:-590}))
  saved=0 alive=1
  while [ "$SECONDS" -lt "$end" ]; do
    [ "$(mt "$file")" != "$before" ] && saved=1
    if ! nvim --server "$s" --remote-expr 1 >/dev/null 2>&1; then alive=0; break; fi
    if [ "$saved" = 1 ]; then
      all=1; for k in "$@"; do set_ "$k" || all=0; done
      [ "$all" = 1 ] && break
    fi
    sleep 0.5
  done
  report() { for k in "$@"; do if set_ "$k"; then echo "$k: set"; else echo "$k: EMPTY"; fi; done; }
  if [ "$saved" = 0 ] && [ "$alive" = 0 ]; then echo "declined: Neovim quit without saving"; exit 3; fi
  if [ "$saved" = 0 ]; then echo "timed out; Neovim still open ($b)"; exit 4; fi
  report "$@"
  [ "$alive" = 1 ] && rex block close "$b" >/dev/null 2>&1
  for k in "$@"; do set_ "$k" || exit 8; done
  exit 0
  ;;
*)
  echo "usage: handoff.sh put|wait|done|edit|secret" >&2
  exit 2
  ;;
esac
