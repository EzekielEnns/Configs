# OpenCode, the coding agent, talking to OpenRouter directly (not through the desktop
# gateway). Built from OpenCode's own flake at a release tag (the `opencode` input in
# flake.nix; to upgrade, change the tag and run `nix flake update opencode`), with this
# file's settings baked into the `opencode` command: OPENCODE_CONFIG (models, routing,
# compaction) and OPENCODE_CLI_CONFIG_CONTENT (the interface). Nothing is read from
# ~/.config/opencode, and the background service inherits both from whichever client
# starts it. No keys here: each OpenRouter key is a saved OpenCode account, entered once
# with `opencode auth login openrouter --method key` and picked with `opencode auth switch
# openrouter <label>` (one personal, one for work). OpenCode keeps them in its own database
# (~/.local/share/opencode/opencode.db), never in this repo or the Nix store.
{ pkgs, lib, inputs, ... }:
let
  deepseek = "deepseek/deepseek-v4.1-flash-1214";

  # Same rule as the gateway's cloud models (nixos/dk.nix): open-weight models from PRC labs
  # go only to established US hosts that keep no prompts or outputs (OpenRouter's ZDR list),
  # and fail rather than fall back to anyone else. All four serve this model in fp8 or better
  # (checked 2026-12-17). Fastest of them first.
  hosts = [ "deepinfra" "together" "fireworks" "baseten" ];
  routing = only: sort: {
    inherit only sort;
    allow_fallbacks = false;
    zdr = true;
    data_collection = "deny";
  };
  usHosts = routing hosts "throughput";

  # Routing per turn, picked in mini's command panel ("Switch model variant") or with its
  # variant-cycle key: the default is the fastest of the four hosts; `cheapest` the lowest
  # price, `quickest` the soonest first token, and one per host to pin it.
  variants =
    [
      { id = "cheapest"; body.provider = routing hosts "price"; }
      { id = "quickest"; body.provider = routing hosts "latency"; }
    ]
    ++ map (h: { id = h; body.provider = routing [ h ] "throughput"; }) hosts;

  notesTools = pkgs.callPackage ./notes/package.nix { };

  # Shell rules, last match wins. Everything asks unless allowed below; what changes live
  # systems or prints credentials is denied (the user runs those, e.g. with `!` in mini).
  shell = effect: patterns: map (p: { action = "shell"; resource = p; inherit effect; }) patterns;
  file = action: effect: patterns: map (p: { inherit action effect; resource = p; }) patterns;
  readOnly = [
    "git status *" "git diff *" "git log *" "git show *" "git branch *" "git rev-parse *"
    "git ls-files *" "git blame *" "git remote -v"
    "ls *" "pwd" "rg *" "grep *" "cat *" "head *" "tail *" "wc *" "which *" "echo *" "jq *"
    "cd *" "find *" "tree *" "sed -n *" "nl *" "file *" "stat *" "du *" "diff *" "sort *" "uniq *"
    "cut *" "tr *" "basename *" "dirname *" "realpath *" "readlink *" "date *" "true"
    "nix eval *" "nix flake metadata *" "nix path-info *"
    "terraform fmt *" "terraform validate *" "terraform plan *" "terraform show *"
    "terraform state list *" "terraform state show *" "terraform providers *" "terraform version *"
    "gcloud * list *" "gcloud * describe *" "gcloud config list *" "gcloud auth list *"
    # Our own tools: links, add-dir, secrets by name, and the Neovim skills' scripts.
    "nvim-link *" "add-dir *" "oc-add-dir *" "oc-secret *" "oc-usage *" "*/handoff.sh *" "*/find.sh *"
    # Rex, short of running something: split and send can start any command, so they ask.
    "rex whoami *" "rex capture *" "rex wait *" "rex block inspect *" "rex block ls *"
    "rex block rename *" "rex block close *" "rex session rename *" "rex hosts *"
  ];
  live = [
    "terraform apply*" "terraform destroy*" "terraform import*" "terraform force-unlock*"
    "terraform state rm*" "terraform state mv*" "terraform state push*"
    "*-auto-approve*" "*-lock=false*" "*--no-verify*"
    "git push --force*" "git push -f*" "git push * --force*" "git push * -f*"
  ];
  # find is read-only except for these, which go back to asking.
  findActions = [ "find * -delete*" "find * -exec*" "find * -execdir*" "find * -ok*" "find * -fprint*" ];
  credentials = [
    "gcloud auth print-*" "gcloud auth application-default print-*" "gcloud * print-*-token*"
    "aws configure get*" "aws configure export-credentials*" "gh auth token*"
    "security find-*-password*"
    "*.config/gcloud*" "*.aws/credentials*" "*.aws/sso/*" "*.ssh/id_*" "*.netrc*"
    "*opencode/service.json*" "*opencode/opencode.db*" "*gh/hosts.yml*"
  ];
  secretFiles = [ "*.tfvars" "*.tfvars.json" "*.tfstate" "*.tfstate.*" "*.env" "*.env.*" "*.envrc" ];
  permissions =
    shell "ask" [ "*" ]
    ++ shell "allow" readOnly
    ++ shell "ask" findActions
    ++ shell "ask" (map (p: "*${lib.removePrefix "*" p}*") secretFiles)
    ++ shell "deny" (live ++ credentials)
    ++ file "read" "ask" (secretFiles ++ [ "~/.kube/*" "~/.docker/config.json" ])
    ++ file "read" "allow" [ "*.env.example" ]
    ++ file "read" "deny" [
      "~/.config/gcloud/*" "~/.aws/credentials" "~/.aws/sso/*" "~/.ssh/id_*" "~/.netrc"
      "~/.config/opencode/service.json" "~/.local/share/opencode/opencode.db*" "~/.config/gh/hosts.yml"
    ]
    ++ file "read" "allow" [ "~/.ssh/*.pub" ]
    # The notes vault changes only through notes_write (its own confirmation), never directly.
    ++ file "edit" "deny" [ "~/Notes/*" "*.tfstate" "*.tfstate.*" ];

  # Commands that touch live systems or remote state always need a fresh yes, even with
  # --auto, and "Always allow" can't be saved for them.
  fresh = [
    "shell:terraform *" "shell:gcloud *" "shell:kubectl *" "shell:aws *" "shell:git push*"
    "shell:rex send*" "shell:rex split*" "shell:*sh -c *"
  ] ++ map (p: "read:${p}") secretFiles ++ map (p: "shell:*${lib.removePrefix "*" p}*") secretFiles;
  policies = lib.concatMap (resource: [
    { action = "experimental.tool.auto"; inherit resource; effect = "deny"; }
    { action = "experimental.permission.save"; inherit resource; effect = "deny"; }
  ]) fresh;

  # opencode.json: models, provider routing, compaction, web search.
  settings = pkgs.writeText "opencode.json" (builtins.toJSON {
    "$schema" = "https://opencode.ai/config.json";
    model = "openrouter/${deepseek}";
    small_model = "openrouter/${deepseek}";
    # Nix upgrades it (the flake input); OpenCode shouldn't replace its own binary.
    update = "disable";
    # Exa answers without a key. With no provider set, websearch stops to ask for one.
    websearch.provider = "exa";
    # Like Claude Code's /add-dir: type `!add-dir` in mini for a fuzzy picker of the folders
    # zoxide knows (in a pane below), or `!add-dir WORDS` for the best match, like `z`. It runs
    # straight away in OpenCode's shell, with no model turn, and adds the folder as a project
    # reference, which OpenCode reloads mid-session (opencode/oc_add_dir.py). Mini can't
    # complete paths outside the project, and custom slash commands always go through the
    # model, so a /add-dir command would be a slow, paid turn without completion.
    # Compact automatically (in the background, before it's needed) once a session is
    # within 20% of the model's window: about 800k tokens on DeepSeek's 1M.
    compaction = {
      auto = true;
      buffer = "20%";
    };
    inherit permissions policies;
    # Rex, code links, credentials, Terraform and commit rules (opencode/instructions.md).
    # ~/.claude/CLAUDE.md and ~/.claude/skills are read too, as they are for Claude Code.
    instructions = [ "${./opencode/instructions.md}" ];
    experimental = {
      # Write-only secrets in the shell's environment, scrubbed from output (oc-secret).
      env_secrets = true;
      # Its own memory: ~/.local/share/opencode/files/{memory,docs,scripts}, which it reads
      # when useful, plus a daily background session that files away what it learned from
      # the day's conversations (sent to the same model, through the same US hosts).
      home_memory = true;
      # Full-text search over past sessions (opencode.session.search/read), local SQLite.
      sqlite_fts = true;
    };
    # The same servers Claude Code has (configs/claude.nix). They go through Code Mode, which
    # lists each server's tools by name and loads a tool's schema only when it's used. The
    # remote ones sign in once each with `opencode mcp auth NAME`.
    mcp.servers = {
      notes = { type = "local"; command = [ "${notesTools}/bin/notes-mcp" ]; };
      linear = { type = "remote"; url = "https://mcp.linear.app/mcp"; };
      notion = { type = "remote"; url = "https://mcp.notion.com/mcp"; };
      granola = { type = "remote"; url = "https://mcp.granola.ai/mcp"; };
      figma = { type = "remote"; url = "https://mcp.figma.com/mcp"; };
      icepanel = { type = "remote"; url = "https://mcp.icepanel.io/mcp"; };
    };
    providers.openrouter.models.${deepseek} = {
      name = "DeepSeek V4.1 Flash 1214 (US, ZDR)";
      inherit variants;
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
  });

  # Interface settings (what OpenCode keeps in cli.json). Mini has no running timer, so show
  # each tool call as it starts (hidden by default) and keep the per-turn duration line.
  # DeepSeek's reasoning is long and second-guesses itself: keep it out of the scrollback.
  cliSettings = builtins.toJSON {
    mini = {
      thinking = "hide";
      tools = "show";
      turn_summary = "show";
    };
  };

  system = pkgs.stdenv.hostPlatform.system;
  upstream = inputs.opencode.packages.${system}.opencode;
  cli = pkgs.symlinkJoin {
    name = "opencode-cli-${upstream.version}";
    paths = [ upstream ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      rm $out/bin/opencode
      makeWrapper ${upstream}/bin/opencode $out/bin/opencode \
        --set OPENCODE_CONFIG ${settings} \
        --set OPENCODE_CLI_CONFIG_CONTENT ${lib.escapeShellArg cliSettings} \
        --set OPENCODE_DISABLE_AUTOUPDATE 1
    '';
  };
  oc = "${cli}/bin/opencode";

  # `opencode` itself. Plain (or with only flags: -c, -s, -m, ...) it opens `opencode mini`, the
  # inline interface like Pi or Claude Code; subcommands (auth, run, stats, ...) pass through,
  # and `opencode-full` is the full-screen one with tabs and side panels. A script rather than
  # a shell function, so bash (the desktop), zsh and Rex's restore (`opencode --session <id>`)
  # all get it. Mini runs with oc-timer beside it, so it needs the session ID up front: a new
  # one gets an ID made here, -c becomes this folder's newest session, -s is kept. --fork makes
  # its ID inside OpenCode, so it runs without the timer.
  launcher = pkgs.writeShellScript "opencode" ''
    if [ $# -gt 0 ] && [ "''${1#-}" = "$1" ]; then exec ${oc} "$@"; fi
    all=("$@") sid= cont= rest=()
    while [ $# -gt 0 ]; do
      case $1 in
        -s|--session) sid=$2; shift 2; continue ;;
        --session=*) sid=''${1#*=} ;;
        -c|--continue) cont=1 ;;
        --fork) exec ${oc} mini "''${all[@]}" ;;
        *) rest+=("$1") ;;
      esac
      shift
    done
    if [ -z "$sid" ] && [ -n "$cont" ]; then
      sid=$(${oc} session list -n 1 --format json 2>/dev/null | ${pkgs.jq}/bin/jq -r '.[0].id // empty')
    fi
    [ -n "$sid" ] || sid="ses_oc$(date +%s)$RANDOM$RANDOM"
    ${timer}/bin/oc-timer "$sid" &
    timer=$!
    trap 'kill $timer 2>/dev/null' EXIT
    trap ':' INT
    ${oc} mini --session "$sid" "''${rest[@]}"
  '';
  opencode = pkgs.runCommand "opencode-${upstream.version}" { } ''
    mkdir -p $out/bin
    ln -s ${launcher} $out/bin/opencode
    ln -s ${oc} $out/bin/opencode-full
    ln -s ${timer}/bin/oc-timer $out/bin/oc-timer
  '';
  addDir = pkgs.writeShellScriptBin "add-dir" ''
    export PATH=${lib.makeBinPath [ pkgs.git pkgs.zoxide pkgs.fzf ]}:$PATH
    exec ${pkgs.python3}/bin/python3 -I ${./opencode/oc_add_dir.py} "$@"
  '';
  timer = pkgs.writeShellScriptBin "oc-timer" ''
    export PATH=${cli}/bin:$PATH
    exec ${pkgs.python3}/bin/python3 -I ${./opencode/oc_timer.py} "$@"
  '';
in
{
  # `oc-usage [DAYS]`: the active key's spend and limit, the account's balance, and
  # OpenCode's token, cache and cost totals (today by default). `add-dir`: see above.
  # `oc-secret NAME`: store a key OpenCode's shell can use as $NAME but never sees.
  home.packages = [
    opencode
    (pkgs.writeShellScriptBin "oc-usage" ''
      export PATH=${cli}/bin:$PATH
      exec ${pkgs.python3}/bin/python3 -I ${./opencode/oc_usage.py} "$@"
    '')
    addDir
    (pkgs.runCommand "oc-add-dir" { } "mkdir -p $out/bin; ln -s ${addDir}/bin/add-dir $out/bin/oc-add-dir")
    (pkgs.writeShellScriptBin "oc-secret" ''
      export PATH=${cli}/bin:$PATH OC_SECRET_BIN=$0
      exec ${pkgs.python3}/bin/python3 -I ${./opencode/oc_secret.py} "$@"
    '')
  ]
  # Code links (instructions.md): the Mac gets nvim-link from configs/nvim-open with Rex;
  # elsewhere only the printer is needed, as clicks are handled on the Mac.
  ++ lib.optional pkgs.stdenv.isLinux (pkgs.writeShellScriptBin "nvim-link" ''
    export PATH="${lib.makeBinPath [ pkgs.jq ]}:$PATH"
    exec ${pkgs.bash}/bin/bash ${./nvim-open/nvim-link.sh} "$@"
  '');
}
