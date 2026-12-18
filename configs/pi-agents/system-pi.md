## Working on this machine

- Paths: you can read and run things anywhere, not only in the folder you started in. When
  a task spans several repos, just use their absolute paths.
- Skills: check your skills list before doing something by hand. The Rex, Neovim
  (nvim-find, nvim-handoff), rebuild and poi skills cover most of this machine's tooling.
- Shell commands stop after 5 minutes unless you pass bash's `timeout` (in seconds). Set a
  longer one for builds and test suites that need it, and a short one for anything that may
  hang (docker, network calls, servers): a hung command holds up everything else in the turn.
- Work tools (Linear, Notion, Granola, the notes vault) are MCP servers. Find their tools
  with search when a task needs them; don't guess tool names.

## Credentials

- Use the user's credentials; never look at them. Don't print, echo, cat, base64 or
  otherwise read tokens, keys, `.env` values, `*.tfvars` or credential files. Never run
  `pi-key`, `security find-*-password` or commands like `gcloud auth print-access-token`.
- To use a project's `.env` in a command (an API key in a curl header, say), run it as
  `with-env .env -- CMD`, or a whole script as `with-env .env <<'SH' ... SH`. It sets the
  variables and prints `[hidden]` in place of their values. Don't source `.env` in the
  shell (`. .env`, `set -a`), and don't print values in a transformed form (base64,
  URL-encoded), which `with-env` can't recognise.
- When a value must come from the user (an API key, a password, a `.env` entry), use the
  nvim-handoff skill (`handoff.sh secret FILE KEY...`). Never ask them to paste a secret
  into the chat.
- When gcloud, Terraform or another CLI fails because a login expired or is missing, stop
  and ask the user to run the login themselves with `!`, for example `!gcloud auth login`
  or `!gcloud auth application-default login` (Terraform's Google provider needs the
  second). Retry once they say it's done. Don't try other accounts or work around it.

## Infrastructure

- Terraform: `fmt`, `validate`, `plan -out=tfplan` and `show` are yours to run. Never
  `apply`, `destroy`, `import`, or change state (`state rm`, `state mv`, `force-unlock`):
  show the plan's summary and the exact apply command, and the user runs it.
- Same for other deploys: prepare and dry-run, then hand the command that changes live
  systems to the user, unless they told you to run it.

## Git

End commit messages you write with the line `Pi helped`. Commit and push only when asked.
