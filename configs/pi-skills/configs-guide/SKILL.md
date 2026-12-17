---
name: configs-guide
description: "Answer questions about what is set up in Zeek's machine config (~/Documents/repos/Configs, a Nix flake with nix-darwin, NixOS, home-manager and a Neovim config): keymaps, Neovim plugins and LSPs, formatters, shell functions and aliases, installed packages, git and lazygit setup, Claude Code settings, hooks and skills, Rex setup. Use when asked \"what's my key for\u2026\", \"do I have\u2026\", \"how is X configured\", \"where do I change\u2026\", \"what did we add for\u2026\", or for a tour of the setup."
---

# What's set up in Configs

The repo at `~/Documents/repos/Configs` is the source of truth. Read it to answer;
don't answer from memory, because it changes often. Quote file paths with line numbers
so Zeek can jump there.

## Live or pending?

The machine runs what was last rebuilt, not what the repo holds. Before saying
something "is set up", check `git -C ~/Documents/repos/Configs status --short`:
a changed or new file may not be applied yet. Say so ("in the repo, live after a
rebuild") and offer the `configs-rebuild` skill. A new file the flake should see
must be tracked by git (`git add`), or the rebuild leaves it out.

## Where things live

| Question about | Look in |
| --- | --- |
| Neovim options, base keymaps, local modules wired at startup | `nvim/lua/init.lua` |
| Leader keymaps (most of them) and which-key groups | `nvim/lua/plugins/which-key.lua` |
| A plugin's own keymaps and settings | `nvim/lua/plugins/<plugin>.lua` (`keys = { … }` blocks) |
| Plugin manager setup | `nvim/lua/config/lazy.lua` |
| LSP servers and their settings, efm linters | `nvim/lua/plugins/lspconfig.lua` |
| Formatters (per filetype) | `nvim/lua/plugins/conform.lua` |
| JS/TS project detection (TS 7 `tsc --lsp` vs typescript-tools, Vite+ `vp fmt` / `vp lint`) | `nvim/lua/jsproject.lua` |
| Treesitter parsers | `nvim/lua/plugins/nvim-treesitter.lua` |
| Tests in the editor (neotest + vitest) | `nvim/lua/plugins/neotest.lua` |
| Claude panes from Neovim: prompt, peek, task queue, fan-out | `nvim/lua/agents.lua` |
| Neovim as Claude Code's IDE (diffs, selection) | `nvim/lua/plugins/claudecode.lua` |
| GitHub PR review in Neovim | `nvim/lua/plugins/octo.lua` |
| Language servers and editor tools installed by Nix | `modules/nvim.nix` |
| zsh setup, shell functions (`cz`, `czi`, `zd`), zoxide, vi mode | `darwin/home.nix` (`programs.zsh`) |
| CLI packages, shell aliases, environment variables | `modules/shell.nix`, `modules/packages.nix` |
| git aliases (`dft`, `dshow`, `dlog`), difftastic, lazygit | `configs/git.nix` |
| Pi: models, settings, MCP servers, extensions, skills | `configs/agents.nix`, `configs/pi-extensions/`, `configs/pi-skills/` |
| Claude Code settings, hooks, MCP servers, skills | `configs/claude.nix`, skill files under `configs/skills/` |
| Rex terminal setup and Lua scripts | `configs/rex.nix`, `configs/rex-*.lua` |
| macOS system settings, Homebrew casks and brews | `darwin/config.nix` |
| NixOS desktop | `nixos/dk.nix` |
| Hosts and flake wiring | `flake.nix`, `CLAUDE.md` |
| Cheatsheets Zeek wrote | `cheatsheets/` |

## Recipes

Every leader keymap with its description, for "what's my key for…":

```sh
cd ~/Documents/repos/Configs/nvim/lua
grep -rnE '"<leader>[^"]*"' --include='*.lua' . | grep -E 'desc' | sed -E 's/^\.\///'
```

That misses keys set with a helper instead of a `desc =` field: `nvim/lua/agents.lua`
maps its `<leader>a…` keys in `M.setup()` (read that function), and `init.lua` sets a
few base maps with `vim.keymap.set`.

A keymap that's taken or free: grep that exact string (`"<leader>tl"`) across
`nvim/lua`. Keys are case sensitive (`<leader>T…` tests, `<leader>t…` terminal/tabs).

Is a tool installed: grep the name in `modules/`, `darwin/` and `configs/`, then
`command -v <tool>` to see whether it is on PATH now.

What a shell function does: read it in `darwin/home.nix`. In Nix strings, `''${`
is a literal `${`.

## Answering

- Lead with the answer (the key, the setting, yes/no), then the file and line.
- For "how do I change X", name the file and the line to edit. Edit only when asked,
  and keep the repo's rule: it is a public repo, so nothing work-related or secret
  goes into it (see `CLAUDE.md`).
- For a tour, group by area (editor, shell, git, Claude, terminal) and keep each to
  the few things worth knowing.
