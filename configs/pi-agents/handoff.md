---
description: Hand the plan we just agreed to a builder subagent (DeepSeek Flash), then review what it did
---
Hand off the plan from this conversation to a builder. Extra notes from the user: $@

1. Write the brief. The builder sees none of this conversation, only what you write, so make
   it complete on its own:
   - **Goal**: one or two sentences, and what "done" looks like.
   - **Context**: the repo, the files and functions involved (paths), and anything you
     learned here that it would otherwise have to rediscover.
   - **Steps**: the plan we agreed, numbered, each with the check that shows it worked.
   - **Constraints**: what's out of scope, and the user's decisions from this conversation.
   Use the plan as agreed; don't add steps the user didn't see. If no plan was agreed yet,
   say so and stop.
2. Run ONE subagent call: agent "builder", task = the brief. Big plans with parts that touch
   different files can go to 2 builders in parallel (`tasks`), one part each; otherwise use one.
3. Review the result yourself before reporting:
   - `git status` and `git diff` the files it changed; read the diff against the plan.
   - Run the plan's checks again.
   - Fix small misses yourself. For anything bigger, tell the user what's wrong first.
4. Report in a few lines: what's done, what the checks showed, and what's left. List any
   commands the builder needed the user's OK for, and offer to run them here.
