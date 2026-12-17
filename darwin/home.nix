{ pkgs, ... }:
{
  imports = [
    ../configs/starship.nix
    ../configs/git.nix
    ../configs/files.nix
    ../configs/tmux.nix
    ../configs/claude.nix
    ../configs/rex.nix
    ../configs/agents.nix
    ../configs/opencode.nix
    ../configs/board.nix
    ../configs/code-index.nix
  ];
  options = { };
  config = {
    home.username = "ezekiel";
    home.homeDirectory = "/Users/ezekiel";
    # ~/go/bin: `go install`ed tools (gopls, dlv, ...) used by neovim
    # ~/.cargo/bin: binaries from `cargo install` (rustup itself comes from modules/nvim.nix).
    home.sessionPath = [ "$HOME/.local/bin" "$HOME/go/bin" "$HOME/.cargo/bin" ];
    home.packages = [
      # The desktop's `ai` command (status, up MODEL, down, logs, chats nuke) over Tailscale.
      (pkgs.writeShellScriptBin "local-ai" ''
        exec ssh -t desktop ai "$@"
      '')
      # (Re)install every Go binary neovim needs from upstream @latest.
      # Run after `brew upgrade go` so they're rebuilt against the new Go.
      (pkgs.writeShellScriptBin "go-tools-install" ''
        set -euo pipefail
        command -v go >/dev/null || { echo "go not found; brew install go"; exit 1; }
        tools=(
          golang.org/x/tools/gopls@latest                        # LSP
          golang.org/x/tools/cmd/goimports@latest                # :GoFmt fallback
          github.com/nametake/golangci-lint-langserver@latest    # golangci_lint_ls
          mvdan.cc/gofumpt@latest                                # :GoFmt
          github.com/fatih/gomodifytags@latest                   # :GoAddTag / :GoRmTag
          github.com/cweill/gotests/gotests@latest               # :GoAddTest
          github.com/josharian/impl@latest                       # :GoImpl
          github.com/koron/iferr@latest                          # :GoIfErr
          github.com/go-delve/delve/cmd/dlv@latest               # :GoDebug
          golang.org/x/vuln/cmd/govulncheck@latest               # gopls codelens
        )
        for t in "''${tools[@]}"; do
          echo "==> $t"
          go install "$t"
        done
        echo "installed into $(go env GOPATH)/bin"
      '')
    ];
    xdg.enable = true;
    programs.home-manager.enable = true;
    programs.zsh = {
      enable = true;
      # Vite+ (vp) manages Node per repo from .node-version. Its installer can't
      # edit these Nix-owned files, so it runs with VP_SELF_SETUP_NO_MODIFY_PATH=1
      # and they load its env here; zshenv covers non-interactive shells too.
      envExtra = ''
        [ -f "$HOME/.config/vite-plus/env" ] && . "$HOME/.config/vite-plus/env"
        # Agent shells (Claude's snapshot) copy zoxide's cd=z functions but not its chpwd
        # hook, so zoxide's doctor warns on every cd unless this is set in every zsh.
        export _ZO_DOCTOR=0
      '';
      initContent = ''
        [ -f "$HOME/.config/vite-plus/env" ] && . "$HOME/.config/vite-plus/env"
        bindkey -v
        # re-bind fzf widgets after vi-mode reset (bindkey -v wipes them)
        if typeset -f fzf-history-widget >/dev/null; then
          bindkey '^R' fzf-history-widget
        fi
        if typeset -f fzf-file-widget >/dev/null; then
          bindkey '^T' fzf-file-widget
        fi
        if typeset -f fzf-cd-widget >/dev/null; then
          bindkey '\ec' fzf-cd-widget
        fi
        eval "$(starship init zsh)"
        # Rex skips shell integration, so mark prompts (OSC 133) ourselves;
        # its prompt-jump scroll mode needs them (configs/rex.nix).
        if [ "$TERM_PROGRAM" = rex ]; then
          _osc133_precmd() { local s=$?; print -n "\e]133;D;$s\a\e]133;A\a"; }
          _osc133_preexec() { print -n '\e]133;C\a'; }
          precmd_functions+=(_osc133_precmd)
          preexec_functions+=(_osc133_preexec)
          PROMPT="$PROMPT"$'%{\e]133;B\a%}'
        fi
        eval "$(direnv hook zsh)"
        eval "$(zoxide init zsh)"
        alias cd=z
        # claude with extra working dirs picked by zoxide, one query per arg:
        #   cz configs hc            -> claude --add-dir <configs> --add-dir <hc>
        #   cz configs -- --resume   -> anything after -- goes to claude as-is
        #   czi                      -> pick dirs interactively (tab to mark several)
        cz() {
          local -a dirs; local d
          while (( $# )) && [[ $1 != -- ]]; do
            d=$(zoxide query -- "$1") || { print -u2 "cz: no zoxide match for '$1'"; return 1; }
            print -u2 "cz: + $d"
            dirs+=(--add-dir "$d"); shift
          done
          [[ $1 == -- ]] && shift
          claude "''${dirs[@]}" "$@"
        }
        czi() {
          local -a dirs; local d
          for d in "''${(@f)$(zoxide query -l | fzf -m --prompt='add-dir> ')}"; do
            [[ -n $d ]] && dirs+=(--add-dir "$d")
          done
          claude "''${dirs[@]}" "$@"
        }
        # Claude joins the nvim in its own Rex window (tab) as its IDE, never one in
        # another tab of the session:
        # nvim's claudecode.lua writes its port to ~/.local/state/claude-ide/.
        # Skipped when the port is already set (panes nvim opened itself) or no
        # live nvim is registered; then Claude starts unpaired, as before.
        claude() {
          if [ -n "''${REX_BLOCK:-}" ] && [ -z "''${CLAUDE_CODE_SSE_PORT:-}" ]; then
            local me id port dir="$HOME/.local/state/claude-ide"
            me=$(rex whoami --json 2>/dev/null)
            for id in $(print -r -- "$me" | ${pkgs.jq}/bin/jq -r '.window_id // empty'); do
              port=$(cat "$dir/''${id//[^A-Za-z0-9-]/_}" 2>/dev/null)
              if [ -n "$port" ] && [ -e "$HOME/.claude/ide/$port.lock" ]; then
                CLAUDE_CODE_SSE_PORT=$port ENABLE_IDE_INTEGRATION=true command claude "$@"
                return
              fi
            done
          fi
          command claude "$@"
        }
        # mid-session: `! zd hc` in Claude prints the line to paste
        zd() { print -- "/add-dir $(zoxide query -- "$@")"; }
      '';
    };
    home.stateVersion = "23.11";
  };
}
