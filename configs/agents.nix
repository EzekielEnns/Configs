# Pi, the coding agent: the daily driver since 2026-12-17. It calls OpenRouter directly with the
# work or personal key (pi-key), so it needs nothing from the desktop. pis, pi-orch and pichat
# still go through the AI gateway on the desktop (LiteLLM :4000, see nixos/dk.nix
# services.ai-stack). Shared by the Mac and the desktop. (omp was tried and
# dropped 2026-10-24: its input bar can't be a closed box; see git history for its config.)
{ lib, pkgs, inputs, ... }:
let
  system = pkgs.stdenv.hostPlatform.system;

  # The gateway listens only on the desktop's Tailscale IP, and the desktop doesn't
  # resolve its own MagicDNS name.
  desktop = if pkgs.stdenv.isDarwin then "desktop" else "100.64.96.125";
  gateway = "http://${desktop}:4000/v1";

  # Pi from its own nixpkgs pin: our pinned unstable still has Pi 0.80.
  agentPkgs = inputs.pi-nixpkgs.legacyPackages.${system};

  models = [
    # Hosted models end with a price tag for the model picker: $ to $$$$ by blended cost per
    # 1M tokens (3 parts input to 1 output, since agent turns are mostly input): $ under $0.50,
    # $$ under $3, $$$ under $6, $$$$ above. Then that typical cost, and input / output, all $ per
    # 1M tokens (OpenRouter, 2026-10-29).
    { id = "planner"; name = "planner: GLM-5.3, US hosts $ ~$0.40 ($0.07 in / $1.40 out)"; contextWindow = 131072; maxTokens = 32768; }
    # 1M on OpenRouter; told 400k so Pi compacts there, before long-context quality drops.
    { id = "cloud-deepseek"; name = "DeepSeek V4.1 Flash, US hosts $ ~$0.21-0.53 ($0.14-0.30 in / $0.42-1.20 out)"; contextWindow = 409600; maxTokens = 32768; }
    { id = "cloud-haiku"; name = "Claude Haiku 5.5 $ ~$0.20 ($0.10 in / $0.50 out)"; contextWindow = 409600; maxTokens = 65536; }
    # Frontier candidates for agent work in pis (nixos/dk.nix cloud-*): 1M+ context, told 400k
    # and 64k like DeepSeek, so Pi compacts before a run's history gets long and costly.
    # Every cloud model goes only to zero-data-retention hosts (nixos/dk.nix). The "-retain"
    # twins skip that for personal projects: cheaper, but the host may keep prompts a while.
    { id = "cloud-deepseek-pro"; name = "DeepSeek V4 Pro 0813 $$ ~$1.30 ($1.04 in / $2.08 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-deepseek-pro-retain"; name = "DeepSeek V4 Pro 0813, keeps data $$ ~$1.30 ($1.04 in / $2.08 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-kimi"; name = "Kimi K3.1 Pro $$ ~$2.00 ($1 in / $5 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-grok"; name = "Grok 4.20 $$ ~$1.56 ($1.25 in / $2.50 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-gemini-flash"; name = "Gemini 3.8 Flash $$ ~$1.65 ($0.83 in / $4.13 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-gpt"; name = "GPT-6.1 Terra $$ ~$2.40 ($1.20 in / $6.00 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-gpt-retain"; name = "GPT-6.1 Terra, keeps data $$ ~$2.00 ($1.00 in / $5.00 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-sonnet"; name = "Claude Sonnet 5.5 $$$ ~$4.00 ($2 in / $10 out)"; contextWindow = 409600; maxTokens = 65536; }
    { id = "cloud-opus"; name = "Claude Opus 5.5 $$$$ ~$8.00 ($4 in / $20 out)"; contextWindow = 409600; maxTokens = 65536; }
    # Worker candidate for pi-orch (`--model desktop/cloud-gptoss`); hosted only, too big for the GPU.
    { id = "cloud-gptoss"; name = "gpt-oss-120b, US hosts $ ~$0.26 ($0.15 in / $0.60 out)"; contextWindow = 131072; maxTokens = 16384; }
    # Research: the 4B runs 4 slots x 16k for quick lookups.
    { id = "agents-a1-4b"; name = "Agents-A1 4B (research, 4 slots x 16k)"; contextWindow = 16384; maxTokens = 8192; }
    # Chat and roleplay, no coding (`pichat`): Nemotron 3.5 Bolt E4B uncensored, 4 slots x 32k.
    # Its chat template thinks unless told not to, so Pi's thinking level goes through as
    # enable_thinking (off = no thinking at all).
    {
      id = "bolt";
      name = "Nemotron Bolt E4B uncensored (chat/RP, 4 slots x 32k)";
      contextWindow = 32768;
      maxTokens = 8192;
      input = [ "text" "image" ]; # Gemma 4 E4B's vision projector (ai-stack nix/module.nix)
      compat = {
        thinkingFormat = "chat-template";
        chatTemplateKwargs.enable_thinking."$var" = "thinking.enabled";
      };
    }
  ] ++ map (p: {
    # pichat planners (ai-stack docs/MODEL-WATCH.md "Plan"): they plan lookups beside Bolt in
    # llama-swap's pichat group, 2 slots x 32k with a 2k thinking budget. Both templates
    # take enable_thinking, so Pi's thinking level reaches them like Bolt's.
    inherit (p) id name;
    contextWindow = 32768;
    maxTokens = 8192;
    compat = {
      thinkingFormat = "chat-template";
      chatTemplateKwargs.enable_thinking."$var" = "thinking.enabled";
    };
  }) [
    { id = "planner-a1"; name = "Planner: Agents-A1 4B (Qwen3.5, 2 x 32k)"; }
    { id = "planner-qwen9b"; name = "Planner: Qwen3.5 9B (2 x 32k)"; }
  ];
  withReasoning = map (m: m // { reasoning = true; }) models;
  # The gateway's models, for pis (the sandbox only reaches the gateway) and pichat.
  piModels = (pkgs.formats.json { }).generate "pi-models.json" {
    providers.desktop = {
      baseUrl = gateway;
      api = "openai-completions";
      apiKey = "local";
      models = withReasoning;
    };
  };

  # Pi's own models: OpenRouter's built-in provider, its key from `pi-key openrouter` (auth.json,
  # set up in home.activation below). Every request goes only to zero-data-retention hosts that
  # don't train on it (except Aion's, which may keep data); DeepSeek only to the US hosts the
  # OpenCode setup uses. Names end with a price tag for the model picker: $ under $0.50 blended (3 parts input to 1 output), $$ under
  # $3, $$$ under $6, $$$$ above; then input / output per 1M tokens (OpenRouter, 2026-12-17).
  # Every model has its real window and its own compaction point (compactAt), with the reason
  # beside it; checked 2026-12-18 against the hosts OpenRouter lists, the model cards,
  # Anthropic's and OpenAI's pricing steps and OpenRouter's context-rot test. Pi's footer counts
  # context toward that point (compact-point.ts), not toward the window.
  # DeepSeek V4.1 Flash follows its model card (huggingface.co/deepseek-ai/
  # DeepSeek-V4.1-Flash-1214, checked 2026-12-17): the full 1M, replies up to 256K (its thinking
  # runs long; all four hosts allow it), temperature and top_p 1.0. It compacts at 256K: V4's
  # 8-needle recall holds above 82% to 256K and falls to 59% at 1M (DeepSeek's V4 blog), and a
  # turn takes ~9 s at 286K but ~17 s at 571K (OpenRouter's context-rot test, 2026-12). The
  # model-tuning skill (pi-skills/model-tuning) is how to pick these for another model.
  # compactAt is ours (it sets compaction below), not Pi's.
  noRetention = { zdr = true; data_collection = "deny"; };
  usHosts = noRetention // {
    only = [ "deepinfra" "together" "fireworks" "baseten" ];
    sort = "throughput"; # the fastest of them first, the others when it's busy (a 429)
  };
  price = input: output: cacheRead: { inherit input output cacheRead; cacheWrite = input; };
  orModels = map (m: { reasoning = true; contextWindow = 409600; maxTokens = 65536; compat.openRouterRouting = noRetention; } // m) [
    {
      id = "deepseek/deepseek-v4.1-flash-1214";
      name = "DeepSeek V4.1 Flash 1214, US hosts $ ($0.10-0.25 in / $0.29-1.00 out)";
      cost = price 0.10 0.46 0.01;
      compat.openRouterRouting = usHosts;
      contextWindow = 1048576;
      maxTokens = 262144;
      samplingParams = { temperature = 1.0; top_p = 1.0; };
      compactAt = 262144;
    }
    {
      id = "deepseek/deepseek-v4-pro-0813";
      name = "DeepSeek V4 Pro 0813, US hosts $ ($0.66 in / $1.98 out)";
      cost = price 0.66 1.98 0.022;
      compat.openRouterRouting = usHosts;
      contextWindow = 1048576;
      maxTokens = 262144; # BaseTen's cap; the card allows 384K
      samplingParams = { temperature = 1.0; top_p = 0.95; }; # the card's agentic setting
      compactAt = 262144; # same V4 MRCR curve as Flash
    }
    {
      id = "z-ai/glm-5.3";
      name = "GLM-5.3 $ ($0.07 in / $1.40 out)";
      cost = price 0.07 1.40 0.069;
      contextWindow = 1048576;
      maxTokens = 128000; # the smallest host cap
      samplingParams = { temperature = 1.0; top_p = 0.95; }; # the card's eval settings
      compactAt = 200000; # no recall curve published; AA-LCR 80%
    }
    {
      id = "anthropic/claude-haiku-5.5";
      name = "Claude Haiku 5.5 $ ($0.10 in / $0.50 out)";
      cost = price 0.10 0.50 0.01;
      contextWindow = 1000000;
      maxTokens = 128000;
      compactAt = 90000; # a request over 100K costs 5x
    }
    {
      id = "moonshotai/kimi-k3.1-pro";
      name = "Kimi K3.1 Pro $$ ($0.21 in / $8.10 out)";
      cost = price 0.21 8.10 0.155;
      contextWindow = 262144; # most hosts serve 1M, but the smallest serves 256K
      maxTokens = 131072;
      samplingParams = { temperature = 1.0; top_p = 0.95; }; # the vendor's eval settings
      compactAt = 200000; # where Moonshot's own BrowseComp run compacts
    }
    {
      id = "google/gemini-3.8-flash";
      name = "Gemini 3.8 Flash $$ ($0.83 in / $4.13 out)";
      cost = price 0.825 4.125 0.0825;
      contextWindow = 1048576;
      compactAt = 200000; # flat 9/12 from 78K to 596K, but turns slow to 32 s
    }
    {
      id = "x-ai/grok-4.20";
      name = "Grok 4.20 $$ ($1.25 in / $2.50 out)";
      cost = price 1.25 2.50 0.20;
      contextWindow = 1000000; # OpenRouter says 2M, xAI's docs 1M
      compactAt = 128000; # no recall data, and possibly a price step at 200K
    }
    {
      id = "openai/gpt-6.1-terra";
      name = "GPT-6.1 Terra $$ ($1 in / $5 out)";
      cost = price 1.0 5.0 0.05;
      contextWindow = 1050000;
      maxTokens = 128000;
      compactAt = 240000; # a request over 272K costs 2x; GPT-6 Luna holds 11/12 to 260K
    }
    {
      id = "anthropic/claude-sonnet-5.5";
      name = "Claude Sonnet 5.5 $$$ ($2 in / $10 out)";
      cost = price 2.0 10.0 0.10;
      contextWindow = 1000000;
      maxTokens = 128000;
      compactAt = 150000; # Anthropic's own compaction default; no recall curve published
    }
    {
      id = "anthropic/claude-opus-5.5";
      name = "Claude Opus 5.5 $$$$ ($4 in / $20 out)";
      cost = price 4.0 20.0 0.20;
      contextWindow = 1000000;
      maxTokens = 128000;
      compactAt = 150000; # Anthropic's own compaction default; no recall curve published
    }
    {
      # Fewer refusals than plain DeepSeek (a V3.2 variant for roleplay and stories), with tools.
      # Its only host, AionLabs, isn't zero-retention: the one exception to noRetention.
      id = "aion-labs/aion-2.0";
      name = "Aion 2.0, keeps data $$ ($0.80 in / $1.60 out)";
      cost = price 0.80 1.60 0.20;
      compat.openRouterRouting = { data_collection = "deny"; };
      contextWindow = 131072;
      maxTokens = 32768; # the host's cap
      compactAt = 90000; # leaves room for a full reply; no recall curve published
    }
  ];
  defaultModel = "deepseek/deepseek-v4.1-flash-1214";
  orModelsJson = (pkgs.formats.json { }).generate "pi-models-openrouter.json" {
    providers.openrouter.models = map (m: removeAttrs m [ "compactAt" ]) orModels;
  };

  # API keys (configs/pi-key): Keychain on macOS, ~/.config/pi/keys on Linux.
  piKey = pkgs.writeShellScriptBin "pi-key" ''exec ${pkgs.bash}/bin/bash ${./pi-key/pi-key.sh} "$@"'';
  # pi [--work|--personal] ...: which account this session bills (OpenRouter, Brave). Without a
  # flag: work under a folder listed in ~/.pi/work-dirs (not in git), else personal.
  piCli = pkgs.writeShellScriptBin "pi" ''
    args=()
    for a in "$@"; do
      case $a in
        --work) export PI_ACCOUNT=work ;;
        --personal) export PI_ACCOUNT=personal ;;
        *) args+=("$a") ;;
      esac
    done
    export PI_ACCOUNT=''${PI_ACCOUNT:-$(${piKey}/bin/pi-key --account)}
    exec ${agentPkgs.pi-coding-agent}/bin/pi "''${args[@]}"
  '';

  # Agents with a free hand: Pi in a job folder under Anthropic's sandbox runtime (writes only
  # there, secrets unreadable, open web, logged), with guard.ts reviewing each command.
  sandboxRuntime = pkgs.callPackage ./sandbox-runtime { };
  notesTools = pkgs.callPackage ./notes/package.nix { };
  piSandbox = pkgs.writeShellScriptBin "pi-sandbox" ''
    export PI_SANDBOX_SRT=${sandboxRuntime}/lib/node_modules/@anthropic-ai/sandbox-runtime/dist/index.js
    # The notes vault: read-only inside, notes_write goes through the launcher (configs/notes).
    export PI_SANDBOX_NOTES_CORE=${notesTools}/lib/notes/core.mjs
    # The gateway host as Pi's models.json names it: "desktop" on the Mac, the Tailscale IP on
    # the desktop itself (where "desktop" doesn't resolve), so the sandbox allows that exact host.
    export PI_SANDBOX_GATEWAY=''${PI_SANDBOX_GATEWAY:-${desktop}}
    # srt on Linux runs bubblewrap (NixOS's setuid wrapper is already on PATH) and needs socat
    # to bridge the network proxy into the sandbox. ripgrep and fd back Pi's grep and find
    # tools (Pi would download its own copies otherwise).
    export PATH=${lib.makeBinPath [ pkgs.socat pkgs.ripgrep pkgs.fd ]}:$PATH
    exec ${pkgs.nodejs_22}/bin/node ${./pi-sandbox/pi-sandbox.mjs} "$@"
  '';
  # pis [JOB_DIR] [PI_ARGS...]: Pi in the sandbox, job folder defaulting to the current one.
  pis = pkgs.writeShellScriptBin "pis" ''
    job=.
    if [ $# -gt 0 ] && [ "''${1#-}" = "$1" ]; then job=$1; shift; fi
    exec ${piSandbox}/bin/pi-sandbox "$job" -- pi "$@"
  '';
  # Decomp toolkit (both machines, also inside pis): REA's CLI with wabt 1.0.42 and Ghidra
  # wired in, plus binaryen and wasm-tools, and nixpkgs' ps: REA checks its cleanup with ps,
  # and the macOS sandbox won't run /bin/ps, which is setuid. REA's own skill assumes its MCP
  # server; Pi has none, so ours says to call the same operations through the CLI. Upgrades:
  # the tool-watch skill.
  wabt = pkgs.callPackage ./rea/wabt.nix { };
  reaPkg = pkgs.callPackage ./rea { };
  # `lsp` tool on the installed language servers (configs/lsp-pi/default.nix).
  lspPi = pkgs.callPackage ./lsp-pi { };
  rea = pkgs.writeShellScriptBin "rea" ''
    export REA_WABT_BIN_DIRECTORY=${wabt}/bin
    export GHIDRA_INSTALL_DIR=${pkgs.ghidra}/lib/ghidra
    export PATH=${lib.makeBinPath [ wabt pkgs.binaryen pkgs.wasm-tools pkgs.procps ]}:$PATH
    exec ${reaPkg}/bin/rea "$@"
  '';
  reaSkill = pkgs.runCommand "rea-skill" { } ''
    src=${reaPkg}/lib/node_modules/rea-agents/skills/reverse-engineer-anything
    mkdir -p $out
    cp -r $src/references $out/references
    # Keep REA's frontmatter (name, description), then our note, then its instructions.
    awk 'NR==1 || !done { print; if (NR > 1 && /^---$/) done = 1; next } { exit }' $src/SKILL.md > $out/SKILL.md
    cat ${./rea/pi-note.md} >> $out/SKILL.md
    awk 'f; /^---$/ && NR > 1 { f = 1 }' $src/SKILL.md >> $out/SKILL.md
  '';
  checkrefs = pkgs.writeShellScriptBin "checkrefs" ''exec ${pkgs.python3}/bin/python3 -I ${./pi-orch/checkrefs.py} "$@"'';
  # Speed, tokens and cost per model, steps and lookups per message (ai-stack docs/SPEED-COST-PLAN.md A).
  piStats = pkgs.writeShellScriptBin "pi-stats" ''exec ${pkgs.python3}/bin/python3 -I ${./pi-stats/pi_stats.py} "$@"'';
  # Points of interest: Jev ranks code, diff hunks or web passages against a question (configs/poi).
  # Code is cut with tree-sitter in a headless Neovim; Neovim and the parsers come from the same
  # nixpkgs so their ABI matches (the editor's own parsers are built at runtime, and the desktop
  # has none). Language servers for --follow are whatever is on PATH.
  poiParsers = pkgs.symlinkJoin {
    name = "poi-ts-parsers";
    paths = with pkgs.vimPlugins.nvim-treesitter-parsers; [
      bash go javascript json lua markdown nix python rust toml tsx typescript yaml
    ];
  };
  poi = pkgs.writeShellScriptBin "poi" ''
    export PATH=$PATH:${lib.makeBinPath [ pkgs.git pkgs.ripgrep ]}
    export POI_NVIM=${pkgs.neovim-unwrapped}/bin/nvim POI_TS_RTP=${poiParsers}
    exec ${pkgs.python3}/bin/python3 -I ${./poi}/poi.py "$@"
  '';
  # Second opinion on an agent's change: test gaming, scope, risk (configs/jev-check). git for the
  # checkpoint diff; jev-check.ts runs it after each pis run.
  # Game-asset / 3D reference images via OpenRouter (configs/imagegen): style + sheet presets,
  # reference images for style matching. Goes through the gateway's /openrouter/images pass-through.
  imagegen = pkgs.writeShellScriptBin "imagegen" ''
    export IMAGEGEN_URL=''${IMAGEGEN_URL:-http://${desktop}:4000/openrouter/images}
    exec ${pkgs.python3}/bin/python3 -I ${./imagegen/imagegen.py} "$@"
  '';
  jevCheck = pkgs.writeShellScriptBin "jev-check" ''
    export PATH=$PATH:${lib.makeBinPath [ pkgs.git ]}
    exec ${pkgs.python3}/bin/python3 -I ${./jev-check/jev_check.py} "$@"
  '';

  writable = name: file: ''
    run mkdir -p "$(dirname "$HOME/${name}")"
    run install -m 600 ${file} "$HOME/${name}"
  '';

  # Web tools: pi-searxng's search config and page extraction, with our index.ts
  # (pi-extensions/web): pages are saved to files and the model gets an outline + path to
  # grep, instead of 30k chars inline; GitHub links fetch raw files instead of cloning.
  piSearxng = (pkgs.callPackage ./pi-searxng { }).overrideAttrs (old: {
    # PDFs: poppler's pdftotext (fetch_content gives one "## Page N" heading per page).
    postPatch = old.postPatch + "\n" + ''
      cp ${./pi-extensions/web/index.ts} index.ts
      substituteInPlace index.ts --replace-fail @PDFTOTEXT@ ${pkgs.poppler-utils}/bin/pdftotext
    '';
    # Not in the package's `files` list, so npm's install would leave it out.
    postInstall = "cp -r ${./pi-extensions/web/steps} $out/lib/node_modules/pi-searxng/steps";
  });

  # Pi's sub-agent extension (shipped as an example in its package): each sub-agent is a
  # separate `pi` process, run alone, in parallel or chained. Its sample agents name
  # Claude models, so ours keep the prompts and use the desktop's. Patched
  # (pi-extensions/subagent.patch) for our 2 llama.cpp slots: at most 2 run at once across
  # calls, per-agent thinking / tool budget / timeout, a shared run directory for notes and
  # pages, saved notes returned even when an agent dies, and local-model agents skip project
  # instructions over 16 KB (a pointer instead), which otherwise fill a 32k window.
  subagentDir = pkgs.applyPatches {
    name = "pi-subagent";
    src = "${agentPkgs.pi-coding-agent}/lib/node_modules/pi-monorepo/examples/extensions/subagent";
    patches = [ ./pi-extensions/subagent.patch ];
  };
  subagentModels = {
    scout = "openrouter/${defaultModel}";
    worker = "openrouter/${defaultModel}";
    planner = "openrouter/deepseek/deepseek-v4-pro-0813";
    reviewer = "openrouter/deepseek/deepseek-v4-pro-0813";
  };
  subagentExtra = { worker = "timeout: 15\n"; };
  subagentFiles = lib.mapAttrs'
    (name: model: lib.nameValuePair ".pi/agent/agents/${name}.md" {
      text = builtins.replaceStrings [ "\nmodel: claude-sonnet-4-5\n" "\nmodel: claude-haiku-4-5\n" ]
        [ "\nmodel: ${model}\n${subagentExtra.${name} or ""}" "\nmodel: ${model}\n${subagentExtra.${name} or ""}" ]
        (builtins.readFile "${subagentDir}/agents/${name}.md");
    })
    subagentModels
  // lib.listToAttrs (map
    (name: lib.nameValuePair ".pi/agent/prompts/${name}.md" { source = "${subagentDir}/prompts/${name}.md"; })
    [ "implement" "implement-and-review" "scout-and-plan" ])
  # Ours (configs/pi-agents): researcher + architect, and the /research and
  # /research-design-build workflows built on them; builder and /handoff, which hands a plan
  # made in the main session (say on Kimi) to a DeepSeek builder and reviews its work.
  // lib.listToAttrs (map
    (name: lib.nameValuePair ".pi/agent/agents/${name}.md" { source = ./pi-agents/${name}.md; })
    [ "researcher" "architect" "reader" "builder" ])
  // lib.listToAttrs (map
    (name: lib.nameValuePair ".pi/agent/prompts/${name}.md" { source = ./pi-agents/${name}.md; })
    [ "research" "research-dig" "research-design-build" "lookup" "handoff" ])
  // {
    ".pi/agent/extensions/subagent/index.ts".source = "${subagentDir}/index.ts";
    ".pi/agent/extensions/subagent/agents.ts".source = "${subagentDir}/agents.ts";
    # Every session: plan, tests first, check as you go (system-code), plus how to work on
    # this machine (system-pi: Rex, Neovim, credentials, infrastructure, git). pis uses
    # system-frontier.md in place of APPEND_SYSTEM.md.
    ".pi/agent/APPEND_SYSTEM.md".text =
      builtins.readFile ./pi-agents/system-code.md + "\n" + builtins.readFile ./pi-agents/system-pi.md;
    ".pi/agent/system-frontier.md".source = ./pi-agents/system-code.md;
    ".pi/agent/extensions/check.ts".source = ./pi-extensions/check.ts; # compile errors after edits (PI_CHECK=0 off)
    ".pi/agent/extensions/outline.ts".source = ./pi-extensions/outline.ts; # `outline` tool
    # Memory across sessions (like Claude Code's): ~/.pi/memory, one file per fact + an index
    # in the system prompt; "remember ..." saves. Files stay on each machine. PI_MEMORY=0 off.
    ".pi/agent/extensions/memory.ts".source = ./pi-extensions/memory.ts;
    # Real cost: OpenRouter's billed cost per reply into the footer and /session; the key's
    # spend today/week/month in the status line (gateway GET /openrouter/key); /usage. PI_COST=0 off.
    ".pi/agent/extensions/cost.ts".source = ./pi-extensions/cost.ts;
    ".pi/agent/extensions/compact-point.ts".source = ./pi-extensions/compact-point.ts; # footer context counts toward the compaction point
    # `reader` workers (PI_CLAIMS_FILE set): can't finish without a valid claims file, and
    # write nothing else. checkrefs checks their quotes (ai-stack docs/ORCHESTRATE-PLAN.md v2).
    ".pi/agent/extensions/claims.ts".source = ./pi-extensions/claims.ts;
    ".pi/agent/extensions/research.ts".source = ./pi-extensions/research.ts;
    # Auto-mode-style review of each command, only under pi-sandbox (PI_GUARD=1).
    ".pi/agent/extensions/guard.ts".source = ./pi-extensions/guard.ts;
    # Vertex AI's open models under pis, opt-in per job (see pi-sandbox.mjs, VERTEX_*).
    ".pi/agent/extensions/vertex.ts".source = ./pi-extensions/vertex.ts;
    # After each pis run: Jev and plain rules on the run's changes (on by default;
    # PI_JEV_CHECK=1|0 or /jev-check on|off per project).
    ".pi/agent/extensions/jev-check.ts".source = ./pi-extensions/jev-check.ts;
    # In Rex: Rex's own startup context, nvim-open:// code links, and the turn timer in the
    # pane label (configs/pi-extensions/rex.ts).
    ".pi/agent/extensions/rex.ts".source = ./pi-extensions/rex.ts;
    ".pi/agent/extensions/add-dir.ts".source = ./pi-extensions/add-dir.ts; # /add-dir, Tab-completed
    ".pi/agent/extensions/sessions.ts".source = ./pi-extensions/sessions.ts; # session_search tool
    ".pi/agent/extensions/rules.ts".source = ./pi-extensions/rules.ts; # a repo's linked rule files, before its first edit
    ".pi/agent/extensions/clipboard.ts".source = ./pi-extensions/clipboard.ts; # copy via OSC 52 (pbcopy is blocked in pis)
    # `poi` tool (frontier models only): Jev-ranked path:line hits for a question about the code.
    ".pi/agent/extensions/poi.ts".source = ./pi-extensions/poi.ts;
    # Web search through the desktop's SearXNG, and page fetch (like Claude's WebFetch).
    ".pi/agent/extensions/searxng".source = "${piSearxng}/lib/node_modules/pi-searxng";
    # Read from ~/.pi, not Pi's agent dir.
    ".pi/searxng.json" = {
      force = true;
      text = builtins.toJSON {
        # web_search / lookup try these in order (pi-extensions/web/steps/search.ts):
        # Brave with the account's key (pi-key brave), then the desktop's Brave and SearXNG
        # through the gateway when it's up, then SearXNG directly.
        searchChain = [ "brave" "gateway:brave" "gateway:searxng" "searxng" ];
        gatewayUrl = "http://${desktop}:4000";
        searxngUrl = "http://${desktop}:8888";
        searxngEngines = "yahoo,wikipedia,github";
        maxResults = 8;
      };
    };
  };

  piSettings = (pkgs.formats.json { }).generate "pi-settings.json" {
    # DeepSeek V4.1 Flash on OpenRouter, the account's key (pi-key). Ctrl+P cycles our models.
    defaultProvider = "openrouter";
    inherit defaultModel;
    enabledModels = map (m: "openrouter/${m.id}") orModels;
    # lsp-pi's after-edit diagnostics duplicate check.ts's compile errors; its tool stays.
    lsp.hookMode = "disabled";
    # Pi compacts when the context passes the window minus reserveTokens, keeping the last
    # keepRecentTokens (default 20k). Long contexts answer worse and cost more per turn, so
    # $ models compact at 200k and the rest at 150k of the 400k they're told, unless a model
    # sets compactAt.
    compaction.modelOverrides = lib.listToAttrs (map
      (m:
        let compactAt = m.compactAt or (if lib.hasInfix " $ (" m.name then 200000 else 150000); in
        lib.nameValuePair "openrouter/${m.id}" { reserveTokens = m.contextWindow - compactAt; })
      orModels)
    # The same rule for Vertex's open models under pis (pi-extensions/vertex.ts tells Pi 400k):
    # GLM-5.2 ($1.40 in) at 150k, DeepSeek V4.1 Flash ($0.30 in) at 200k.
    // {
      "vertex/zai-org/glm-5.2-maas".reserveTokens = 409600 - 150000;
      "vertex/deepseek-ai/deepseek-v4.1-flash-maas".reserveTokens = 409600 - 200000;
    };
    hideThinkingBlock = true; # Ctrl+T shows it
    quietStartup = true; # no list of context files, skills, prompts and extensions at launch
    showHardwareCursor = true; # Pi's drawn cursor looked squished
    editorPaddingX = 1;
  };
  # Work tools and the notes vault over MCP. Pi reaches their tools through codemode (searched
  # and called from a script), so none of their schemas sit in the prompt. Sign in once per
  # machine: `pi mcp login linear` (and notion, granola); tokens go to ~/.pi/agent/mcp-auth.json.
  piMcp = (pkgs.formats.json { }).generate "pi-mcp.json" {
    mcpServers = {
      notes = { command = "${notesTools}/bin/notes-mcp"; description = "The user's notes vault (Obsidian): search, read, recent, write to Agents/ or Inbox/"; };
      linear = { url = "https://mcp.linear.app/mcp"; description = "Linear: issues, projects, cycles, comments, documents"; };
      notion = { url = "https://mcp.notion.com/mcp"; description = "Notion: pages, databases, search, comments, meeting notes"; };
      granola = { url = "https://mcp.granola.ai/mcp"; description = "Granola: the user's meeting notes and transcripts"; };
    };
  };
  # Pi's own skills (configs/pi-skills), rewritten from the Claude ones for Pi; the Neovim skills
  # bring their scripts from configs/skills.
  piSkills = pkgs.runCommand "pi-skills" { } ''
    cp -r ${./pi-skills} $out
    chmod -R u+w $out
    cp ${./skills/nvim-find/find.sh} $out/nvim-find/find.sh
    cp ${./skills/nvim-handoff/handoff.sh} $out/nvim-handoff/handoff.sh
  '';
  # pichat's own settings: Bolt only, thinking hidden like the coding setup's.
  chatNotesTools = "notes_search,notes_read,notes_recent,notes_write";
  piChatSettings = (pkgs.formats.json { }).generate "pi-chat-settings.json" {
    defaultProvider = "desktop";
    defaultModel = "pichat";
    enabledModels = [ "desktop/pichat" "desktop/bolt" ];
    hideThinkingBlock = true; # Ctrl+T shows it
    showHardwareCursor = true;
    editorPaddingX = 1;
  };
in
{
  imports = [ ./notes ]; # the shared notes vault's tools, for Pi and the shell

  home.packages = [
    rea
    wabt
    pkgs.binaryen
    pkgs.wasm-tools
    pkgs.ghidra
    piCli # pi, with --work / --personal
    piKey
    # The everyday shortcuts: piw = Pi on the work account, pip = personal. (pip shadows
    # Python's pip only where no venv or python is ahead of it on PATH: none is, today.)
    (pkgs.writeShellScriptBin "piw" ''exec ${piCli}/bin/pi --work "$@"'')
    (pkgs.writeShellScriptBin "pip" ''exec ${piCli}/bin/pi --personal "$@"'')
    # with-env [FILE] -- CMD: run with a .env's variables, their values hidden in the output.
    (pkgs.writeShellScriptBin "with-env" ''exec ${pkgs.python3}/bin/python3 -I ${./with-env/with-env.py} "$@"'')
    # oc2pi SESSION_ID: carry an OpenCode session on in Pi (configs/oc2pi).
    (pkgs.writeShellScriptBin "oc2pi" ''exec ${pkgs.python3}/bin/python3 -I ${./oc2pi/oc2pi.py} "$@"'')
    checkrefs
    piStats
    poi
    imagegen
    jevCheck
    sandboxRuntime # srt
    piSandbox
    pis
    # pichat [PI_ARGS...]: chat, roleplay and lookups in one. Its own agent dir (~/.pi/chat):
    # chat system prompt, the web and notes extensions, own sessions. desktop/pichat is a
    # virtual model (pi-extensions/chat-router.ts): Bolt chats; messages that need facts go to
    # Qwen3.5 9B with lookup and dig, and Bolt reads those pages with thinking off.
    (pkgs.writeShellScriptBin "pichat" ''
      export PI_CODING_AGENT_DIR=$HOME/.pi/chat PI_READER_MODEL=bolt PI_READER_THINKING=0
      exec ${agentPkgs.pi-coding-agent}/bin/pi --model desktop/pichat \
        --no-context-files --no-skills --no-prompt-templates \
        --no-builtin-tools --tools lookup,dig,${chatNotesTools} \
        --append-system-prompt "Today is $(date +%Y-%m-%d)." "$@"
    '')
    # Runs reader workers over a ledger's slices and checks their claims (ORCHESTRATE-PLAN.md v2).
    (pkgs.writeShellScriptBin "pi-orch" ''
      export PI_ORCH_CHECKREFS=${checkrefs}/bin/checkrefs
      exec ${pkgs.python3}/bin/python3 -I ${./pi-orch/orch.py} "$@"
    '')
  ];

  home.file = subagentFiles // {
    ".pi/agent/skills/rea".source = reaSkill;
  } // lib.mapAttrs' (name: _: lib.nameValuePair ".pi/agent/skills/${name}" { source = "${piSkills}/${name}"; })
    (builtins.readDir ./pi-skills) // {
    ".pi/agent/extensions/lsp-pi".source = "${lspPi}/lib/node_modules/lsp-pi";
    ".pi/agent/models.json" = {
      force = true;
      source = orModelsJson;
    };
    # pis copies this one in as its models.json: the sandbox only reaches the gateway.
    ".pi/agent/models-gateway.json".source = piModels;
    # pichat's agent dir: none of the coding prompts or extensions above.
    ".pi/chat/SYSTEM.md".source = ./pi-agents/system-chat.md;
    ".pi/chat/models.json" = {
      force = true;
      source = piModels;
    };
    ".pi/chat/extensions/searxng".source = "${piSearxng}/lib/node_modules/pi-searxng";
    ".pi/chat/extensions/router.ts".source = ./pi-extensions/chat-router.ts;
    ".pi/chat/extensions/notes".source = "${notesTools}/lib/notes"; # images -> notes, with approval
  };

  # Pi writes lastChangelogVersion into its settings, so it needs a writable copy.
  # Pi writes to its settings (lastChangelogVersion) and mcp.json (/mcp exposure changes), so
  # they're writable copies, replaced on each switch. auth.json keeps whatever `/login` stored;
  # only its OpenRouter entry is set: a command, so the key never sits in a file or the env.
  home.activation.piSettings = lib.hm.dag.entryAfter [ "writeBoundary" ]
    (writable ".pi/agent/settings.json" piSettings + writable ".pi/chat/settings.json" piChatSettings
      + writable ".pi/agent/mcp.json" piMcp + ''
      auth="$HOME/.pi/agent/auth.json"
      run mkdir -p "$HOME/.pi/agent"
      [ -s "$auth" ] || run install -m 600 /dev/null "$auth"
      tmp=$(mktemp)
      ${pkgs.jq}/bin/jq --arg k "!${piKey}/bin/pi-key openrouter" \
        'if type == "object" then . else {} end | .openrouter = {type: "api_key", key: $k}' \
        "$auth" >"$tmp" 2>/dev/null || echo '{}' | ${pkgs.jq}/bin/jq --arg k "!${piKey}/bin/pi-key openrouter" '.openrouter = {type: "api_key", key: $k}' >"$tmp"
      run install -m 600 "$tmp" "$auth"
      rm -f "$tmp"
    '');
}
