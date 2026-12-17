---
name: nvim-handoff
description: Hand a file edit or secrets to the user in Neovim. Opens their Neovim in your Rex tab, puts the change in the buffer unsaved with the cursor on it (or empty KEY= lines in an env file), waits for them to save, checks, closes the pane. Use when they say "let me save it", "put it in my neovim", "hand it to me", "I'll add the key/secret/token", when a guard hook locks a file, or whenever a value must come from the user and you must not see it (API keys, passwords, tokens, .env files).
---

# Hand an edit or a secret to the user's Neovim

```sh
H=~/.pi/agent/skills/nvim-handoff/handoff.sh
```

Run each command below **in the foreground, with bash (it waits for the user and is
exempt from the bash timeout)**. The command itself waits for the user. Don't use a background job or a
polling loop, and don't end your turn while it runs.

## A change for them to save: `edit`

1. Write the full new text of FILE to a temp file NEW (copy FILE, apply the change).
2. Tell the user in one line what the change is and that `:w` saves it.
3. Run `$H edit FILE NEW`. It opens Neovim, puts NEW in FILE's buffer unsaved with the cursor
   on the first changed line, waits, checks, and closes what it opened.
4. Exit code:
   - `0` saved as intended. Done.
   - `3` they quit without saving: declined. Say so and stop.
   - `5` saved, but different from NEW: read FILE and say what they changed.
   - `4` timed out: the pane is still open; the output says how to close it later.
   - `6` they have unsaved edits in Neovim: nothing touched. Tell them, retry when asked.

Several files: one `edit` at a time.

## Secrets they type themselves: `secret`

You never see, type, print or read secret values. Not in chat, not in commands, not by
`cat`/`grep` of the file afterwards.

1. FILE must be git-ignored (the command refuses otherwise, exit 7: add it to `.gitignore`).
2. Tell the user which keys to fill in, in one line.
3. Run `$H secret FILE KEY...` (e.g. `$H secret .env OPENAI_API_KEY DB_PASSWORD`). It
   makes FILE mode 0600, adds an empty `KEY=` line for each missing key, and opens a fresh
   Neovim with no swap, undo or history files, in insert mode on the first empty key.
4. Output lists each key as `set` or `EMPTY`, never its value. Exit `0` all set; `8` saved
   with some empty; `3` quit without saving; `4` timed out. It closes the pane itself.
5. To use the values, have the program read FILE (e.g. `set -a; . ./.env; set +a` inside the
   command that needs them). Never echo them.

## Rules

- The only Neovim you may touch is the one in your own Rex tab. Driving it any other way:
  the `nvim-find` skill. Other Rex work (panes, reading a terminal): the `rex` skill.
- Changes go into the buffer **unsaved**. The user saves. You never save for them.
- Don't open Neovim ahead of time or leave one you opened behind.

## Lower-level steps (for agents that can wait in the background)

`$H put FILE NEW` prints `SOCKET BLOCK OPENED`; `$H wait FILE NEW SOCKET [SECONDS]` exits
like `edit`; `$H done FILE SOCKET BLOCK OPENED` closes what `put` opened. `edit` is these
three in one call.
