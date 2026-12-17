# OpenCode, the coding agent, talking to OpenRouter directly (not through the desktop
# gateway). The binary comes from Homebrew (darwin/config.nix), which tracks releases faster
# than nixpkgs. No keys here: each OpenRouter key is a saved OpenCode account, entered once
# with `opencode auth login openrouter --method key` and picked with `opencode auth switch
# openrouter <label>` (one personal, one for work). OpenCode keeps them in its own database
# (~/.local/share/opencode/opencode.db), never in this repo or the Nix store.
{ ... }:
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
      providers.openrouter.models.${deepseek} = {
        name = "DeepSeek V4.1 Flash 1214 (US, ZDR)";
        # 1M on OpenRouter; told 400k so it compacts before long-context quality drops
        # (same as Pi's cloud-deepseek in configs/agents.nix).
        limit = { context = 409600; output = 32768; };
        body.provider = usHosts;
      };
    };
  };
}
