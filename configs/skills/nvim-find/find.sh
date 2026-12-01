#!/usr/bin/env bash
# Find the Neovim in the agent's own Rex tab, or open one there. Never looks at or
# touches a Neovim in another tab or session.
#   find.sh [DIR] [--open] [--look]
# Prints SOCKET<TAB>BLOCK<TAB>CWD. With several in the tab, the one open in DIR wins
# (DIR defaults to the git root of the current folder). --open starts Neovim below the
# agent's pane when the tab has none. --look prints, as JSON, what the user is looking
# at there instead: file, line, mode, selection, word and diagnostics under the cursor.
set -euo pipefail

open=0 look=0 dir=""
for a in "$@"; do
  case "$a" in
  --open) open=1 ;;
  --look) look=1 ;;
  *) dir="$a" ;;
  esac
done
[ -n "${REX_BLOCK:-}" ] || { echo "not in a Rex pane (no REX_BLOCK)" >&2; exit 2; }
[ -n "$dir" ] || dir=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
dir=$(cd "$dir" && pwd -P)
base="${TMPDIR:-/tmp}"
base="${base%/}/nvim.$USER"

# The panes in the agent's tab, the agent's own left out.
win=$(rex whoami --json | sed -n 's/.*"window_id": *"\([^"]*\)".*/\1/p')
tab=$(rex block ls -w "$win" -q --short=false | grep -v "^$REX_BLOCK$" || true)

# Each Neovim knows the Rex pane it was started in ($REX_BLOCK in its environment).
# Asking reads nothing else and shows nothing, so Neovims in other tabs are never
# touched; only the ones whose pane is in this tab are kept.
found=""
for s in "$base"/*/*; do
  [ -S "$s" ] || continue
  b=$(nvim --server "$s" --remote-expr '$REX_BLOCK' 2>/dev/null) || continue
  if [ -n "$b" ] && grep -qx "$b" <<<"$tab"; then
    c=$(nvim --server "$s" --remote-expr 'getcwd()' 2>/dev/null || true)
    found+="$s"$'\t'"$b"$'\t'"$c"$'\n'
  fi
done

if [ -n "$found" ]; then
  hit=$(printf '%s' "$found" | awk -F'\t' -v d="$dir" '$3==d {print; exit}')
  [ -n "$hit" ] || hit=$(printf '%s' "$found" | head -1)
elif [ "$open" -eq 1 ]; then
  mkdir -p "$base/rex"
  s="$base/rex/$(basename "$dir")-$$.0"
  b=$(rex split -b "$REX_BLOCK" --split=below --ratio 65 --label nvim -c "$dir" -- nvim --listen "$s")
  b=$(grep -o 'block:[^[:space:]]*' <<<"$b" | head -1)
  for _ in $(seq 20); do
    nvim --server "$s" --remote-expr 1 >/dev/null 2>&1 && break
    sleep 0.3
  done
  sleep 0.5
  hit="$s"$'\t'"$b"$'\t'"$dir"
else
  echo "no Neovim in this Rex tab" >&2
  exit 1
fi

if [ "$look" -eq 0 ]; then
  printf '%s\n' "$hit"
  exit 0
fi

# What the user is looking at. When their window isn't a file (a file panel, a
# picker, a terminal), the window they were in before it is read instead. A live
# selection is read without leaving visual mode; otherwise the last one ('< '>).
s=${hit%%$'\t'*}
nvim --server "$s" --remote-expr "luaeval('(function()
  local win = vim.api.nvim_get_current_win()
  if vim.bo.buftype ~= \"\" or vim.bo.filetype:match(\"^Diffview\") then
    local prev = vim.fn.win_getid(vim.fn.winnr(\"#\"))
    if prev ~= 0 and vim.bo[vim.api.nvim_win_get_buf(prev)].buftype == \"\" then win = prev end
  end
  return vim.api.nvim_win_call(win, function()
    local m = vim.fn.mode()
    local live = m:match(\"^[vV\\22]\") ~= nil and win == vim.api.nvim_get_current_win()
    local a = vim.fn.getpos(live and \"v\" or \"\\x27<\")
    local b = vim.fn.getpos(live and \".\" or \"\\x27>\")
    local sel = {}
    if a[2] > 0 and b[2] > 0 then
      local ok, r = pcall(vim.fn.getregion, a, b, { type = live and m or vim.fn.visualmode() })
      if ok then sel = r end
    end
    local d = vim.diagnostic.get(0, { lnum = vim.fn.line(\".\") - 1 })
    return vim.json.encode({
      file = vim.fn.expand(\"%:p\"),
      line = vim.fn.line(\".\"), col = vim.fn.col(\".\"),
      mode = m, window_is_current = (win == vim.api.nvim_get_current_win()),
      selection = { live = live, from = a[2], to = b[2], text = table.concat(sel, \"\\n\") },
      word = vim.fn.expand(\"<cword>\"),
      diagnostics = vim.tbl_map(function(x) return x.message end, d),
    })
  end)
end)()')"
echo
