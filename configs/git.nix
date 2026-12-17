{config, pkgs, ...}:
{
    options = {};
    config = {
        # ~/.config/git/ignore was a hand-made file before Nix wrote it.
        xdg.configFile."git/ignore".force = true;
        programs.git = {
        enable = true;
        # Global ignores (~/.config/git/ignore): per-machine agent files that never belong in a
        # repo. .opencode/opencode.json holds the project references oc-add-dir writes.
        ignores = [
            "**/.claude/settings.local.json"
            "**/.opencode/opencode.json"
        ];
        signing = {
            # SSH signing — reuses ~/.ssh/github key, no GPG needed.
            # Per-commit opt-in via `git commit -S`. Flip signByDefault to true
            # once both machines have ~/.ssh/github.pub present.
            format = "ssh";
            key = "~/.ssh/github.pub";
            signByDefault = false;
        };
        settings = {
            user = {
                name  = "Zeke";
                email = "ezekiel.enns@protonmail.com";
            };

            alias.capri-sun = "!f() { if [ \"\$1\" = \"-a\" ]; then git commit -am \"\$(git rev-parse --abbrev-ref HEAD) \$2\"; else git commit -m \"\$(git rev-parse --abbrev-ref HEAD) \$1\"; fi; }; f";

            init.defaultBranch = "main";
            mergetool.nvimdiff.cmd = "nvim -d -c \"wincmd l\" -c \"norm ]c\" \"$LOCAL\" \"$MERGED\" \"$REMOTE\"";
            difftool.nvimdiff.cmd = "nvim -d  \"$LOCAL\" \"$REMOTE\"";
            push.default = "current";
            # `push.default = current` already pushes a new branch to a same-named
            # remote branch, but leaves it untracked. This sets the upstream on
            # that first push, so `git status` shows ahead/behind and a bare
            # `git pull` works without anyone remembering `push -u`.
            push.autoSetupRemote = true;
            pull.rebase = true;
            rebase.autoStash = true;
            fetch.prune = true;

            # difftastic: structural diffs (ignores reformatting, aligns by
            # syntax). Opt-in only — plain `git diff` stays a normal patch,
            # because agents and `git apply` read it.
            #   git dft            working tree     git dlog   log -p with difft
            #   git dshow <rev>    one commit       git difftool -t difftastic
            alias.dft = "-c diff.external=difft diff";
            alias.dshow = "-c diff.external=difft show --ext-diff";
            alias.dlog = "-c diff.external=difft log -p --ext-diff";
            difftool.difftastic.cmd = "difft \"$LOCAL\" \"$REMOTE\"";
            difftool.prompt = false;
        };
        };

        home.packages = [ pkgs.difftastic ];

        # lazygit (snacks' <leader>gg opens it). Diffs go through difftastic;
        # `|` in lazygit cycles to the plain git pager.
        programs.lazygit = {
            enable = true;
            settings.git.pagers = [
                { externalDiffCommand = "difft --color=always"; }
                { colorArg = "always"; }
            ];
        };
    };
}
