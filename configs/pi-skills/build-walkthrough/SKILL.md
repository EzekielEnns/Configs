---
name: build-walkthrough
description: Build a planned change in whole phases with the user. Agree each phase's code-level plan first, build it uncommitted, then guide the user through it in their own open Neovim, one view at a time, with the cursor on the line being explained, until they say "commit". Use when the user asks to work in phases, to align before each phase, to review each phase before it is committed, to "walk me through it" or "walk me through it in code", to "bring up the diff", for "the review setup with rex", or says "next" during a walkthrough.
---

# Build walkthrough

The user plans the work with you, reads every phase in their own Neovim while you
explain it, and steers it file:line by file:line. Nothing is edited before they say
go, and nothing is committed before they say "commit".

## 1. Agree the phases

- Show only whole phases (phase 0, phase 1, …), never 0a/0b. Any finer split is your own
  checklist. Put the phase table on the ticket if there is one.
- Each phase has one purpose, is small enough to read in one sitting, and says what ends it.
- Work in the checkout the user's Neovim is open in, on its branch. No new worktrees.
- Save the agreed mode (whole phases, align first, walk in their Neovim) to memory so a
  compaction doesn't lose it. The user often compacts between phases.

## 2. Before each phase: the plan, in code

Read what the phase touches first, then post the plan and stop. Edit nothing yet.

- **What it delivers**, in one or two lines, including what a person will notice (often nothing).
- **One section per part**, each with a short code sample of how it will be built: the new
  type or message, the key function, the one table where a rule lives. Show the shape,
  not the whole file.
- **Checks**: what will be run (the repo's full check, end-to-end tests) and which
  fixtures and tests change with the contract.
- **Numbered questions**, each with your recommendation and the alternative.

When an answer is fuzzy ("some yes", "wtf do you mean by X", "idk"):
- Explain what you meant in plain words, with a link to where it came from (a design
  frame, a ticket, a file:line). If you can't say what something does, say it's a guess
  and leave it out until someone confirms.
- Restate your reading as a concrete proposal with code, and ask one yes/no question.
- Drop what the user says isn't worth it; don't argue for it twice.

Start building only on a go.

## 3. Build the phase

- Leave everything uncommitted. Post a one-line status when you move to a new part
  ("Core and three checks are rewritten; now the adapters, then the tests").
- Run the repo's full check and the end-to-end suite. When something fails, find out
  whether your change caused it before reporting: rerun it alone, check for stale
  containers or services running old code. Fix the cause, including small tooling gaps
  you find on the way, and report them.
- Generate migrations with the repo's own command. Don't apply one to a shared database.

## 4. Find the user's Neovim

Use the `nvim-find` skill: `~/.pi/agent/skills/nvim-find/find.sh REPO --open` gives the
socket of the Neovim in your own Rex tab and its pane, or opens one below you there.
Never use a Neovim in another tab. Drive it the way that skill says (normal mode first, never over
unsaved changes), and check the pane with `rex capture` after every move.

## 5. The stop after each phase

Open the phase as a Diffview (working tree against HEAD) on the first file in reading
order, confirm it on screen, then tell the user, in this order:

1. The phase is built and uncommitted, what passed (with counts), any flake and why you
   believe it is one, and where the diff is open.
2. **Reading order**: the files grouped by layer (contracts, core, checks, adapters and
   wiring, tests), one line each on what changed. Name the best file to read for the rules.
3. **Different from the plan**, and why.
4. **Look closely at**: behaviour changes, things that are costly to change later, what
   was left out on purpose.
5. "Tell me what to change, or say commit."

## 6. The walkthrough

When the user asks to be walked through it:

- **One view at a time**: one file in one window (`:only`), the cursor on the line that
  matters (`:N` then `zt`). Don't split unless asked.
- Say how many views there are, then for each one: a heading `View N of M: <what it is>`,
  the file and line the cursor is on, a short excerpt, and bullets that each start with a
  line number ("**Line 97, `settingsProblem`:** …"). Add a table when there are rules or
  options, and a "rule for anyone adding X" line when the view sets a convention.
- End every view with `Say "next" for view N+1: <file>, <what it shows>.` and wait.
- On "next", move their Neovim first, check it on screen, then explain.

## 7. Feedback during the walkthrough

The user points at code as `path:line:col` or by view.

- **A small, direct correction** ("default should be block"): make it, rerun the
  relevant checks, `:checktime` so their buffer reloads, show the changed snippet, and
  mention any other places that follow the same pattern as a question. Then offer to
  carry on at the same view.
- **A change in direction** ("these should be env settings", "use a proper lib for
  this"): propose first. Say what you'd change, show code, give a table of the options,
  ask the questions. Nothing is edited until go.
- After a change: rerun the full check and end-to-end suite, put their cursor on the new
  code, report what changed, anything that broke on the way, and what's not done, then
  resume the walkthrough where it stopped.

## Rules

- One commit per phase, only after the user says "commit". Never amend an earlier
  phase's commit; a later fix is its own commit.
- Never push, open a pull request or deploy as part of a phase. Ask first.
- Don't close or rearrange the user's windows beyond what the current view needs; leave
  panes they opened alone.
- If a phase turns up something the plan missed, raise it at the stop with a
  recommendation. Don't build it in unasked.
