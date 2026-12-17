---
name: configs-rebuild
description: Rebuild and switch Zeek's MacBook Nix config (~/Documents/repos/Configs, nix-darwin) in a Rex pane below the agent, where Zeek approves sudo with Touch ID, then report the result. Use after changing anything in the Configs repo, or when asked to "rebuild", "apply the config", "darwin-rebuild" or "switch".
---

# Configs rebuild

The rebuild needs sudo, and that approval is Zeek's: always run it in a visible Rex
pane, never in the agent's own shell, and never try to get around the prompt.

1. Check first. In ~/Documents/repos/Configs, run `git status --short` and tell Zeek
   in one line what will be applied, including uncommitted changes that aren't
   yours (the switch applies the whole working tree).
2. Start it in a pane below:

   ```sh
   rex split -s "$REX_SESSION" -b "$REX_BLOCK" --split=below --ratio 40 --keep-open \
     -c ~/Documents/repos/Configs -- sudo darwin-rebuild switch --flake .#macbook --impure
   ```

   `--impure` lets it load private repos cloned next to Configs (s-chan),
   as the desktop rebuild does. It prints the new block's ID. Tell Zeek: "rebuild running below; touch the
   sensor when sudo asks."
3. Wait for it: `rex wait -s "$REX_SESSION" BLOCK --for 20m` returns the rebuild's exit
   status (it can take minutes; `rex wait` is exempt from the bash timeout, so just wait). Then read the end with
   `rex capture -s "$REX_SESSION" -b BLOCK | tail -40`.
4. Report: success or the actual error lines. On an evaluation error, fix it and go
   back to step 2. Don't retry a failure blindly.
5. Say what needs a restart, based on what changed: `/mcp` and reconnect for MCP
   servers (e.g. the notes tools), a new shell for zsh or Starship, and `/reload`
   (or a new Pi) for Pi settings, skills or extensions.
6. Close the pane with `rex block close -s "$REX_SESSION" BLOCK` once Zeek has seen
   the result, unless they want it kept.

For the NixOS desktop, use the desktop-rebuild skill instead.
