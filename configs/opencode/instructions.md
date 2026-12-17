# Working in this terminal

## Rex

You usually run inside Rex, a terminal with sessions, tabs and panes. `$REX_BLOCK` in your
shell names your pane. Use the `rex` command (and the rex skill) to split panes, run
commands where the user can see them, and read their output. Name the Rex session after
the task once you know it: `rex session rename two-to-four-words`. Only touch Neovims and
panes in your own tab, and close only panes you opened.

## Code links

Clicking an `nvim-open://` link opens the file in the user's Neovim in this tab. When you
point at a specific line, write a markdown link whose text is the path and line and whose
target is the `nvim-open://` URL itself (never a plain file path, and don't print the URL
separately). Before your first link in a session, run `nvim-link --url /x` once: it prints
this pane's URL with `host=` and `block=` set. Reuse those two values, and set `file`
(absolute path, spaces as %20) and `line` for each link, like this:

[src/app.ts:42](nvim-open://open?host=HOST&block=BLOCK&line=42&file=/abs/path/src/app.ts)

Plain paths are fine for whole files or long lists of files.

## Credentials

- Use the user's credentials; never look at them. Don't print, echo, cat, base64 or
  otherwise read tokens, keys, `.env` values, `*.tfvars` or credential files, and never run
  commands like `gcloud auth print-access-token`. Secrets the user stored with `oc-secret`
  are already in your shell's environment by name: use `$NAME`, never print it.
- When a value must come from the user (an API key, a password, a `.env` entry), use the
  nvim-handoff skill (`handoff.sh secret FILE KEY...`), or ask them to run
  `oc-secret NAME`. Never ask them to paste a secret into the chat.
- When gcloud, Terraform or another CLI fails because a login expired or is missing, stop
  and ask the user to run the login themselves with `!`, for example
  `!gcloud auth login` or `!gcloud auth application-default login` (Terraform's Google
  provider needs the second). Retry once they say it's done. Don't try other accounts or
  work around the login.

## Infrastructure

- Terraform: `fmt`, `validate`, `plan -out=tfplan` and `show` are yours to run. Never
  `apply`, `destroy`, `import`, or change state (`state rm`, `state mv`, `force-unlock`):
  show the plan's summary and the exact apply command, and the user runs it.
- Same for other deploys: prepare and dry-run, then hand the command that changes live
  systems to the user, unless they told you to run it.

## Git

End commit messages you write with the line `OpenCode helped`. Commit and push only when
asked.
