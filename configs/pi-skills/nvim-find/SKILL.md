---
name: nvim-find
description: Find the Neovim in the agent's own Rex tab (or open one there), read what the user is looking at in it (file, line, selection, diagnostics), and drive it remotely (open files, put the cursor on a line, show a diff). Use when the user says "check what I'm looking at", "explain my selection", "what's this error", "find my neovim", "open it in my neovim", "show me in nvim", "put the cursor on…", when a walkthrough or review needs their editor, or before any `nvim --server` command.
---

# The user's Neovim in this tab

**Rule: the only Neovim you may read or drive is the one in your own Rex tab.** Never
look for, read or send keys to a Neovim in another tab or session, even if it's open
in the same repo. If this tab has none, open one here or ask.

```sh
F=~/.pi/agent/skills/nvim-find/find.sh
$F [DIR]          # SOCKET<TAB>BLOCK<TAB>CWD of the Neovim in this tab; exit 1 if none
$F [DIR] --open   # the same, opening Neovim below your pane (in DIR) when there's none
$F [DIR] --look   # JSON: what the user is looking at in it
```

It matches each Neovim to its pane through the `$REX_BLOCK` it was started with, which
shows nothing and changes nothing. With several in the tab, the one open in `DIR`
(default: the current git root) wins. A pane opened with `--open` is the user's
afterwards: leave it open.

## "Check what I'm looking at"

`--look` gives `file`, `line`, `col`, `mode`, `word` under the cursor, `diagnostics` on
that line, and `selection` (`text`, `from`, `to`, and `live` when it's still
highlighted; otherwise it's the last one they made). When their window isn't a file
(the Diffview file panel, a picker, a terminal), it reads the window they were in
before, and `window_is_current` is false.

Then read the file around that line yourself, and answer about that code. If the
selection is empty and the request was about "this", use the line under the cursor
and its function. If what they mean is in a floating window (hover, picker),
`rex capture -b "$BLOCK" --trim` shows the screen.

## Driving it

Check first: never send keys while the user has unsaved changes or is mid-edit.

```sh
nvim --server "$S" --remote-expr 'mode() . " " . &modified'   # want "n 0"
```

Start from normal mode with `<C-\><C-n>`, and reload files you changed with `:checktime`:

```sh
nvim --server "$S" --remote-send '<C-\><C-n>:checktime<CR>:edit src/env.ts<CR>:184<CR>zt'
nvim --server "$S" --remote-send '<C-\><C-n>:only<CR>'          # one file on screen
nvim --server "$S" --remote-send '<C-\><C-n>:DiffviewOpen<CR>'  # uncommitted diff
```

Then check the screen with `rex capture -b "$BLOCK" --trim | head -20`. If `mode()`
isn't `n` or `&modified` is 1, tell the user what you were about to show and let them
get there.
