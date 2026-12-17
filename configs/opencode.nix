# OpenCode, the coding agent, talking to OpenRouter directly (not through the desktop
# gateway). The binary comes from Homebrew (darwin/config.nix), which tracks releases faster
# than nixpkgs. No keys here: each OpenRouter key is a saved OpenCode account, entered once
# with `opencode auth login openrouter --method key` and picked with `opencode auth switch
# openrouter <label>` (one personal, one for work). OpenCode keeps them in its own database
# (~/.local/share/opencode/opencode.db), never in this repo or the Nix store.
{ pkgs, ... }:
let
  deepseek = "deepseek/deepseek-v4.1-flash-1214";

  # Same rule as the gateway's cloud models (nixos/dk.nix): open-weight models from PRC labs
  # go only to established US hosts that keep no prompts or outputs (OpenRouter's ZDR list),
  # and fail rather than fall back to anyone else. All four serve this model in fp8 or better
  # (checked 2026-12-17). Fastest of them first.
  usHosts = {
    only = [ "deepinfra" "together" "fireworks" "baseten" ];
    allow_fallbacks = false;
    zdr = true;
    data_collection = "deny";
    sort = "throughput";
  };
in
{
  xdg.configFile."opencode/opencode.json" = {
    force = true;
    text = builtins.toJSON {
      "$schema" = "https://opencode.ai/config.json";
      model = "openrouter/${deepseek}";
      small_model = "openrouter/${deepseek}";
      # Homebrew upgrades it; OpenCode shouldn't replace its own binary.
      update = "disable";
      # Exa answers without a key. With no provider set, websearch stops to ask for one.
      websearch.provider = "exa";
      # Compact automatically (in the background, before it's needed) once a session is
      # within 20% of the model's window: about 800k tokens on DeepSeek's 1M.
      compaction = {
        auto = true;
        buffer = "20%";
      };
      providers.openrouter.models.${deepseek} = {
        name = "DeepSeek V4.1 Flash 1214 (US, ZDR)";
        # DeepSeek's model card (huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash-1214,
        # checked 2026-12-17): 1M context, max_tokens of at least 256K (thinking runs long),
        # temperature 1.0 and top_p 1.0. All four hosts allow 256K out.
        limit = { context = 1048576; output = 262144; };
        body = {
          provider = usHosts;
          temperature = 1.0;
          top_p = 1.0;
        };
      };
    };
  };

  # Settings for the interface (cli.json). Mini has no running timer, so show each tool call
  # as it starts (hidden by default) and keep the per-turn duration line in scrollback.
  xdg.configFile."opencode/cli.json" = {
    force = true;
    text = builtins.toJSON {
      mini = {
        tools = "show";
        turn_summary = "show";
      };
    };
  };

  # Plain `opencode` (or with only flags: -c, -p, -m, ...) opens `opencode mini`, the inline
  # interface like Pi or Claude Code, not the full-screen one with tabs and side panels.
  # Subcommands (auth, run, stats, ...) pass through. `command opencode` gets the full one.
  # Mini runs with oc-timer beside it, so it needs to know the session ID up front: a new one
  # gets an ID made here, -c becomes this folder's newest session, -s is kept. --fork makes
  # its ID inside OpenCode, so it runs without the timer.
  programs.zsh.initContent = ''
    opencode() {
      if [[ $# -gt 0 && $1 != -* ]]; then command opencode "$@"; return; fi
      local -a args=("$@") rest=()
      local sid= cont= i=1
      while (( i <= $#args )); do
        case $args[i] in
          -s|--session) sid=$args[i+1]; (( i += 2 )); continue ;;
          --session=*) sid=''${args[i]#*=} ;;
          -c|--continue) cont=1 ;;
          --fork) sid=fork ;;
          *) rest+=("$args[i]") ;;
        esac
        (( i++ ))
      done
      if [[ $sid == fork ]]; then command opencode mini "$@"; return; fi
      if [[ -z $sid && -n $cont ]]; then
        sid=$(command opencode session list -n 1 --format json 2>/dev/null | ${pkgs.jq}/bin/jq -r '.[0].id // empty')
        [[ -z $sid ]] && { command opencode mini "$@"; return; }
      fi
      [[ -z $sid ]] && sid="ses_oc$(date +%s)$RANDOM$RANDOM"
      oc-timer "$sid" &!
      local timer=$!
      { command opencode mini --session "$sid" "''${rest[@]}" } always { kill $timer 2>/dev/null }
    }
  '';

  # `oc-usage [DAYS]`: the active key's spend and limit, the account's balance, and
  # OpenCode's token, cache and cost totals (today by default).
  home.packages = [
    (pkgs.writeShellScriptBin "oc-usage" ''exec ${pkgs.python3}/bin/python3 -I ${./opencode/oc_usage.py} "$@"'')
    (pkgs.writeShellScriptBin "oc-timer" ''exec ${pkgs.python3}/bin/python3 -I ${./opencode/oc_timer.py} "$@"'')
  ];
}
