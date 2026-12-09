{ config, lib, pkgs, aiMemoryPackage ? null, herdrPackage, herdrPiExtension, minimalAgentSetup, hostName, agentProfile ? hostName, ... }:
let
  drivaProxyUrl = "http://ai-server.netbird.driva.io:8317";
  proxyKeyFile = "$HOME/.config/driva/proxy-key";

  codexVersion = "0.162.1";
  enablePi = agentProfile != "ryzen";
  # servidor-principal is the ai-server: its Claude Code keeps the defaults
  # and reaches the proxy from settings.json (see claudeSettings). OpenCode
  # keeps the Driva proxy, and Codex also uses the ai-server proxy.
  enableCodex = true;
  useClaudeProxy = hostName != "servidor-principal";

  # Reuse Sol's Codex metadata for the proxy's separate 6.1 model ID. Fable's
  # unqualified alias routes to an unavailable upstream, so Ryzen uses the
  # explicit Claude namespace accepted by Responses.
  codexCatalog =
    let
      catalog = builtins.fromJSON (builtins.readFile ./codex-models.json);
      catalogWithSol61 = catalog // {
        models = builtins.concatLists (map (model:
          if model.slug == "gpt-6-sol" then [
            model
            (model // {
              slug = "gpt-6.1-sol";
              display_name = "GPT 6.1 Sol";
              description = "GPT-6.1 Sol Codex model.";
            })
          ] else [ model ]
        ) catalog.models);
      };
      selectedCatalog = if agentProfile != "ryzen" then catalogWithSol61 else
        catalogWithSol61 // {
          models = map (model:
            if model.slug == "claude-fable-5-1" then
              model // { slug = "claude/claude-fable-5-1"; }
            else model
          ) catalogWithSol61.models;
        };
    in pkgs.writeText "codex-models.json" (builtins.toJSON selectedCatalog);

  codex-package = pkgs.stdenvNoCC.mkDerivation {
    pname = "codex";
    version = codexVersion;
    # `codex-code-mode-host` ships as a separate release asset; code mode fails
    # closed unless it sits next to the `codex` binary.
    srcs = [
      (pkgs.fetchurl {
        url = "https://github.com/openai/codex/releases/download/rust-v${codexVersion}/codex-x86_64-unknown-linux-musl.tar.gz";
        hash = "sha256-hvJo2BuJjz4UTF7P8q0v2ixYAuBC1hlbclOP4PoSUFc=";
      })
      (pkgs.fetchurl {
        url = "https://github.com/openai/codex/releases/download/rust-v${codexVersion}/codex-code-mode-host-x86_64-unknown-linux-musl.tar.gz";
        hash = "sha256-RYI56kXB/FCNiWlfGAqzUvKDRwmopGkppEZvTwQ5mto=";
      })
    ];
    sourceRoot = ".";
    nativeBuildInputs = [ pkgs.makeWrapper ];
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 codex-x86_64-unknown-linux-musl $out/bin/codex
      install -Dm755 codex-code-mode-host-x86_64-unknown-linux-musl $out/bin/codex-code-mode-host
      runHook postInstall
    '';
    postFixup = ''
      wrapProgram $out/bin/codex --prefix PATH : ${lib.makeBinPath [ pkgs.ripgrep pkgs.bubblewrap ]}
    '';
    meta = pkgs.codex.meta // {
      changelog = "https://github.com/openai/codex/releases/tag/rust-v${codexVersion}";
    };
  };

  claude-code-package = pkgs.callPackage ../../packages/claude-code.nix { };
  pi-package = pkgs.callPackage ../../packages/pi.nix { };
  opencode-package = pkgs.callPackage ../../packages/opencode.nix { };

  # Levels the Driva catalog advertises for a model. Everything else is marked
  # unsupported so pi never offers an effort the proxy would reject.
  piThinkingLevels = supported:
    lib.genAttrs [ "off" "minimal" "low" "medium" "high" "xhigh" "max" ]
      (level: if builtins.elem level supported then level else null);

  mkDrivaModel =
    { id
    , name
    , contextWindow
    , maxTokens ? 128000
    , levels ? [ "low" "medium" "high" "xhigh" "max" ]
    }: {
      inherit id name contextWindow maxTokens;
      reasoning = true;
      input = [ "text" "image" ];
      thinkingLevelMap = piThinkingLevels levels;
    };

  # Context windows mirror codex-models.json: the proxy catalog is what the
  # endpoint actually accepts, and it stays below the larger advertised ceiling.
  drivaResponsesModels = map mkDrivaModel [
    { id = "gpt-6-astra"; name = "GPT 6.0 Astra"; contextWindow = 272000; }
    { id = "gpt-6-sol"; name = "GPT 6.0 Sol"; contextWindow = 272000; }
    { id = "gpt-6.1-sol"; name = "GPT 6.1 Sol"; contextWindow = 272000; }
    { id = "gpt-6-luna"; name = "GPT 6.0 Luna"; contextWindow = 272000; }
    {
      id = "glm-5.3";
      name = "GLM 5.3";
      contextWindow = 272000;
      maxTokens = 131072;
      levels = [ "low" "medium" "high" ];
    }
    {
      id = "glm-5.3-flash";
      name = "GLM 5.3 Flash";
      contextWindow = 272000;
      maxTokens = 131072;
      levels = [ "low" "medium" "high" ];
    }
    {
      id = "kimi-k3";
      name = "Kimi K3";
      contextWindow = 1048576;
      maxTokens = 131072;
      levels = [ "low" "high" "max" ];
    }
  ];

  # The proxy only routes Claude through its `claude/` namespace, serving it as
  # native Anthropic Messages. Same prefix ANTHROPIC_DEFAULT_*_MODEL already uses.
  drivaMessagesModels = map mkDrivaModel [
    { id = "claude/claude-fable-5-1"; name = "Claude Fable 5.1"; contextWindow = 1000000; }
    { id = "claude/claude-opus-5-5"; name = "Claude Opus 5.5"; contextWindow = 1000000; }
    { id = "claude/claude-sonnet-5"; name = "Claude Sonnet 5"; contextWindow = 1000000; }
  ];

  # Share the proxy's supported IDs and limits with Pi. V2 uses native provider
  # packages and reads the credential at runtime, including in its shared server.
  opencodeModels = models: lib.listToAttrs (map (model: {
    name = model.id;
    value = {
      inherit (model) name;
      capabilities = {
        tools = true;
        input = model.input;
        output = [ "text" ];
        reasoning = {
          supported = true;
          effort = lib.filter (level: model.thinkingLevelMap.${level} != null)
            [ "low" "medium" "high" "xhigh" "max" ];
        };
      };
      # Use xhigh for new OpenCode sessions when the proxy advertises it for
      # the model. Models with a lower ceiling keep the provider default.
      settings = lib.optionalAttrs (model.thinkingLevelMap.xhigh != null) {
        reasoningEffort = "xhigh";
      };
      limit = { context = model.contextWindow; output = model.maxTokens; };
    };
  }) models);

  driva-proxy-token = pkgs.writeShellScriptBin "driva-proxy-token" ''
    set -eu

    key_file="''${XDG_CONFIG_HOME:-$HOME/.config}/driva/proxy-key"
    if [ ! -r "$key_file" ]; then
      echo "Driva proxy key not found at $key_file" >&2
      exit 1
    fi

    exec ${pkgs.coreutils}/bin/cat "$key_file"
  '';

  codex-updater = pkgs.writeShellApplication {
    name = "codex-local-update";
    runtimeInputs = with pkgs; [ curl jq coreutils gnutar gzip util-linux ];
    text = builtins.readFile ../../scripts/update-codex;
  };

  codex-driva = pkgs.writeShellScriptBin "codex" ''
    set -eu
    if [ "''${1:-}" = update ]; then
      shift
      exec ${codex-updater}/bin/codex-local-update ${lib.escapeShellArg codexVersion} "$@"
    fi

    codex_binary="${config.home.homeDirectory}/.local/share/codex-cli/current/codex"
    if [ ! -x "$codex_binary" ]; then
      codex_binary="${codex-package}/bin/codex"
    fi
    export PATH="${lib.makeBinPath [ pkgs.ripgrep pkgs.bubblewrap ]}:$PATH"

    DRIVA_PROXY_API_KEY="$(${driva-proxy-token}/bin/driva-proxy-token)"
    export DRIVA_PROXY_API_KEY

    exec "$codex_binary" \
      -c 'model_provider="driva_proxy"' \
      -c 'tui.theme="nord"' \
      -c 'model_catalog_json="${codexCatalog}"' \
      -c 'service_tier="fast"' \
      -c 'check_for_update_on_startup=false' \
      -c 'model_providers.driva_proxy.name="Driva ai-server model proxy"' \
      -c 'model_providers.driva_proxy.base_url="${drivaProxyUrl}/v1"' \
      -c 'model_providers.driva_proxy.wire_api="responses"' \
      -c 'model_providers.driva_proxy.env_key="DRIVA_PROXY_API_KEY"' \
      "$@"
  '';

  pi-driva = pkgs.writeShellScriptBin "pi" ''
    set -eu

    # The Nix launcher uses the system loader, so tell Herdr which screen
    # manifest applies before it starts the hidden Pi process.
    export HERDR_AGENT=pi

    # The session exports ANTHROPIC_API_KEY for Claude Code, and pi reads any
    # provider credential it finds, which would list every built-in Anthropic
    # model next to the proxy catalog. Only Driva should be reachable here.
    for name in $(env | sed -n 's/^\([A-Z0-9_]*\(API_KEY\|AUTH_TOKEN\)\)=.*/\1/p'); do
      unset "$name"
    done

    DRIVA_PROXY_API_KEY="$(${driva-proxy-token}/bin/driva-proxy-token)"
    export DRIVA_PROXY_API_KEY

    exec ${pi-package}/bin/pi "$@"
  '';

  codex-openai = pkgs.writeShellScriptBin "codex-openai" ''
    if [ "''${1:-}" = update ]; then
      shift
      exec ${codex-updater}/bin/codex-local-update ${lib.escapeShellArg codexVersion} "$@"
    fi

    codex_binary="${config.home.homeDirectory}/.local/share/codex-cli/current/codex"
    if [ ! -x "$codex_binary" ]; then
      codex_binary="${codex-package}/bin/codex"
    fi
    export PATH="${lib.makeBinPath [ pkgs.ripgrep pkgs.bubblewrap ]}:$PATH"

    exec "$codex_binary" \
      -c 'model_provider="openai"' \
      -c 'tui.theme="nord"' \
      "$@"
  '';

  codexProxySettings = pkgs.writeText "codex-proxy-settings.json" (builtins.toJSON {
    model_provider = "driva_proxy";
    model_catalog_json = "${codexCatalog}";
    tui.theme = "nord";
    check_for_update_on_startup = false;
    model_providers.driva_proxy = {
      name = "Driva ai-server model proxy";
      base_url = "${drivaProxyUrl}/v1";
      wire_api = "responses";
      env_key = "DRIVA_PROXY_API_KEY";
    };
  });
in
{
  xdg.configFile."opencode/opencode.json".text = builtins.toJSON {
    "$schema" = "https://opencode.ai/config.json";
    model = "driva/gpt-6.1-sol";
    update = "disable";
    providers = {
      driva = {
        name = "Driva Proxy";
        package = "@opencode/ai/providers/openai-compatible-responses";
        settings = {
          baseURL = "${drivaProxyUrl}/v1";
          apiKey = "{file:~/.config/driva/proxy-key}";
        };
        # Kimi is absent from the proxy's current /v1/models inventory.
        models = opencodeModels (lib.filter (model: model.id != "kimi-k3") drivaResponsesModels);
      };
      driva-claude = {
        name = "Driva Claude";
        package = "@opencode/ai/providers/anthropic-compatible";
        settings = {
          baseURL = "${drivaProxyUrl}/v1";
          apiKey = "{file:~/.config/driva/proxy-key}";
        };
        # Fable's advertised alias currently resolves to an unavailable upstream.
        models = opencodeModels (lib.filter (model: model.id != "claude/claude-fable-5-1") drivaMessagesModels);
      };
    };
  };
  xdg.configFile."opencode/cli.json".text = builtins.toJSON ({
    "$schema" = "https://opencode.ai/v2/cli.json";
    theme = { name = "nord"; mode = "dark"; };
  } // lib.optionalAttrs (hostName == "servidor-principal") {
    # Herdr V2 TUI plugin (modules/home/herdr-server.nix).
    plugins = [ "./herdr-opencode" ];
  });

  # Keep the user-local launcher in sync with Home Manager package updates.
  home.file.".local/bin/codex" = lib.mkIf enableCodex { source = "${codex-driva}/bin/codex"; };
  home.file.".local/bin/codex-openai" = lib.mkIf enableCodex { source = "${codex-openai}/bin/codex-openai"; };

  # Desktop conversations reload the user config, so CLI overrides alone do not
  # reliably select the provider. Preserve the app's other mutable settings.
  home.activation.codexProxy = lib.mkIf enableCodex (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.python3.withPackages (ps: [ ps.tomlkit ])}/bin/python \
      - "${config.home.homeDirectory}/.codex/config.toml" ${codexProxySettings} <<'PY'
    import json, os, pathlib, shutil, sys, tempfile
    import tomlkit

    path = pathlib.Path(sys.argv[1])
    desired = json.loads(pathlib.Path(sys.argv[2]).read_text())
    original = path.read_text() if path.exists() else ""
    document = tomlkit.parse(original)
    for key in ("model_provider", "model_catalog_json", "check_for_update_on_startup"):
        document[key] = desired[key]
    providers = document.setdefault("model_providers", tomlkit.table())
    providers["driva_proxy"] = desired["model_providers"]["driva_proxy"]
    tui = document.setdefault("tui", tomlkit.table())
    tui["theme"] = desired["tui"]["theme"]
    updated = tomlkit.dumps(document)
    if updated != original:
        path.parent.mkdir(parents=True, exist_ok=True)
        backup = path.with_name("config.toml.before-managed-proxy")
        if path.exists() and not backup.exists():
            shutil.copy2(path, backup)
        fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=".config-proxy-")
        try:
            with os.fdopen(fd, "w") as output:
                output.write(updated)
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
    PY
  '');

  # pi reads this file every time the model picker opens, so the proxy catalog
  # stays declarative. The key itself is resolved by the wrapper, not stored.
  home.file.".pi/agent/models.json" = lib.mkIf enablePi {
    text = builtins.toJSON {
      providers = {
        driva = {
          baseUrl = "${drivaProxyUrl}/v1";
          api = "openai-responses";
          apiKey = "$DRIVA_PROXY_API_KEY";
          models = drivaResponsesModels;
        };
        driva-claude = {
          baseUrl = drivaProxyUrl;
          api = "anthropic-messages";
          apiKey = "$DRIVA_PROXY_API_KEY";
          models = drivaMessagesModels;
        };
      };
    };
  };

  # Keep Pi's custom Nord theme declarative. Pi hot-reloads the active theme
  # when this file changes.
  home.file.".pi/agent/themes/jarvis-nord.json" = lib.mkIf enablePi {
    source = ./pi-themes/jarvis-nord.json;
  };

  # Preserve Pi settings while keeping the selected theme managed.
  home.activation.piTheme = lib.mkIf enablePi (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.python3}/bin/python - "${config.home.homeDirectory}/.pi/agent/settings.json" <<'PY'
    import json
    import os
    import pathlib
    import shutil
    import sys
    import tempfile

    path = pathlib.Path(sys.argv[1])
    original = path.read_text() if path.exists() else ""
    try:
        document = json.loads(original) if original else {}
    except json.JSONDecodeError:
        document = {}
    if not isinstance(document, dict):
        document = {}
    document["theme"] = "JARVIS Nord"
    updated = json.dumps(document, indent=2, ensure_ascii=False) + "\n"
    if updated != original:
        path.parent.mkdir(parents=True, exist_ok=True)
        backup = path.with_name("settings.json.before-managed-theme")
        if path.exists() and not backup.exists():
            shutil.copy2(path, backup)
        fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=".settings-theme-")
        try:
            with os.fdopen(fd, "w") as output:
                output.write(updated)
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
    PY
  '');

  # Same file `herdr integration install pi` writes; pinning the asset from
  # the herdr flake keeps it declarative and in lockstep with the binary.
  home.file.".pi/agent/extensions/herdr-agent-state.ts" = lib.mkIf enablePi {
    source = herdrPiExtension;
  };

  # Clean up Claude Code's mutable settings file without replacing any
  # permission, hook, or model data. On servidor-principal it also points
  # Claude Code at the ai-server proxy, so it works outside a Fish shell too.
  home.activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.python3}/bin/python - "${config.home.homeDirectory}/.claude/settings.json" \
      "${lib.optionalString (!useClaudeProxy) drivaProxyUrl}" \
      "${config.home.homeDirectory}/.config/driva/proxy-key" <<'PY'
    import json, os, pathlib, shutil, tempfile, sys

    path = pathlib.Path(sys.argv[1])
    proxy_url, key_file = sys.argv[2], pathlib.Path(sys.argv[3])
    original = path.read_text() if path.exists() else ""
    try:
        document = json.loads(original) if original else {}
    except json.JSONDecodeError:
        document = {}
    if not isinstance(document, dict):
        document = {}
    environment = document.get("env")
    if isinstance(environment, dict):
        # The effort level is selected by Claude's per-model settings. Keeping
        # this legacy environment override makes it win over the current
        # session and produces a misleading startup warning.
        environment.pop("CLAUDE_CODE_EFFORT_LEVEL", None)
    if proxy_url:
        # The key is copied privately to this machine and never enters Git or
        # the Nix store. Claude's own model aliases are left untouched.
        if not isinstance(environment, dict):
            environment = document["env"] = {}
        environment["ANTHROPIC_BASE_URL"] = proxy_url
        if key_file.is_file():
            environment["ANTHROPIC_AUTH_TOKEN"] = key_file.read_text().strip()
    # The managed Nord theme was dropped in favour of Claude Code's default
    # look. Only clear that old value, so a theme picked in /config stays.
    if document.get("theme") == "custom:nord":
        del document["theme"]
    updated = json.dumps(document, indent=2, ensure_ascii=False) + "\n"
    if updated != original:
        path.parent.mkdir(parents=True, exist_ok=True)
        backup = path.with_name("settings.json.before-managed-theme")
        if path.exists() and not backup.exists():
            shutil.copy2(path, backup)
        fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=".settings-theme-")
        try:
            with os.fdopen(fd, "w") as output:
                output.write(updated)
            os.replace(temporary, path)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)
    PY
  '';

  systemd.user.services.ai-memory = lib.mkIf (!minimalAgentSetup) {
    Unit.Description = "Local shared memory for coding agents";
    Service = {
      ExecStart = "${aiMemoryPackage}/bin/ai-memory serve --transport http --bind 127.0.0.1:49374 --enable-web";
      Environment = [
        "AI_MEMORY_DATA_DIR=${config.xdg.dataHome}/ai-memory"
        "PATH=${lib.makeBinPath [ pkgs.git pkgs.coreutils ]}"
      ];
      Restart = "on-failure";
      RestartSec = 5;
      UMask = "0077";
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Refresh native hook commands when the pinned package changes. The upstream
  # installer merges with existing Codex hooks and backs up edited files.
  home.activation.aiMemory = lib.mkIf (!minimalAgentSetup && enableCodex)
    (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -f "${config.xdg.dataHome}/ai-memory/config.toml" ]; then
      run ${aiMemoryPackage}/bin/ai-memory --data-dir "${config.xdg.dataHome}/ai-memory" init
    fi
    run ${aiMemoryPackage}/bin/ai-memory install-mcp --client codex --apply
    # The installer preserves read-only Nix store permissions when copying hooks.
    # Make its local copies writable before a repeated install overwrites them.
    if [ -d "${config.xdg.dataHome}/ai-memory/hooks" ]; then
      run ${pkgs.findutils}/bin/find "${config.xdg.dataHome}/ai-memory/hooks" \
        -type f -user "${config.home.username}" \
        -exec ${pkgs.coreutils}/bin/chmod u+w {} +
    fi
    run ${aiMemoryPackage}/bin/ai-memory install-hooks --agent codex \
      --hooks-dir ${aiMemoryPackage}/share/ai-memory/hooks \
      --server-url http://127.0.0.1:49374 --project-strategy repo-root --apply
  '');

  home.packages = with pkgs; lib.optionals enableCodex [
    codex-driva
    codex-openai
  ] ++ [
    claude-code-package
    driva-proxy-token
    opencode-package

    # Both hosts track this repository, so both need the git credential helper.
    gh

    herdrPackage
    # herdr-core (`hc`) runs the Herdr desktop app's terminals, locally and on
    # machines added in the app over SSH (packages/herdr-app.nix).
    (callPackage ../../packages/herdr-core.nix { })

    # firstmate (~/firstmate) refuses to dispatch without these. Its own
    # installers use brew, npm -g and curl | sh, none of which fit NixOS.
    # tmux, no-mistakes, chrome-devtools-axi and lavish-axi are left out.
    (callPackage ../../packages/axi-tools { })
    (callPackage ../../packages/treehouse.nix { })
    btop
    jq
    kubectl
    nodejs_22
  ] ++ lib.optional enablePi pi-driva ++ lib.optionals (!minimalAgentSetup) [
    (callPackage ../../packages/chatgpt.nix { codexCli = codex-driva; })
    aiMemoryPackage

    # Base useful for local development and agent tools.
    pnpm
    python3
    gcc
    gnumake
    pkg-config
    git-lfs
    google-cloud-sdk
    ripgrep
    fd
  ];

  home.sessionVariables = lib.optionalAttrs useClaudeProxy {
    ANTHROPIC_BASE_URL = drivaProxyUrl;
    ANTHROPIC_DEFAULT_OPUS_MODEL = "claude/claude-opus-5-5";
    ANTHROPIC_DEFAULT_SONNET_MODEL = "claude/claude-sonnet-5";
    ANTHROPIC_DEFAULT_HAIKU_MODEL = "claude/claude-haiku-4-5-20251001";
    ANTHROPIC_DEFAULT_FABLE_MODEL = "claude/claude-fable-5-1";
  } // lib.optionalAttrs (!minimalAgentSetup) {
    CLAUDE_CODE_DISABLE_ADAPTIVE_THINKING = "1";
    CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1";
  };

  programs.direnv = lib.mkIf (!minimalAgentSetup) {
    enable = true;
    nix-direnv.enable = true;
  };

  programs.fish = {
    shellAliases = lib.optionalAttrs (!minimalAgentSetup) {
      # The official updater keeps the current Claude Code binary here. The
      # Nix package can lag behind new model aliases (including Fable 5.1).
      # Drop stale values inherited by an already-running graphical session.
      claude = "env -u CLAUDE_CODE_EFFORT_LEVEL /home/wagner/.local/bin/claude";
      zed = "zeditor";
      claude-max = "env ANTHROPIC_MODEL=claude/opus claude";
      claude-codex = "env ANTHROPIC_MODEL=codex/opus claude";
      claude-glm = "env ANTHROPIC_MODEL=glm/opus claude";
    };

    interactiveShellInit = lib.mkAfter (''
      # Clear a value inherited by the graphical session before launching
      # Claude from an interactive shell.
      set -e CLAUDE_CODE_EFFORT_LEVEL
    '' + (if useClaudeProxy then ''
      # The key is copied privately to this machine and never enters Git or
      # the Nix store. Both Claude Code and Codex use the same proxy account.
      if test -r "${proxyKeyFile}"
        set -gx ANTHROPIC_API_KEY (string trim < "${proxyKeyFile}")
      end
    '' else ''
      # Drop Driva overrides inherited from an older graphical/Herdr session,
      # without discarding credentials or models configured for Anthropic.
      if test "$ANTHROPIC_BASE_URL" = "${drivaProxyUrl}"
        set -e ANTHROPIC_BASE_URL
        set -e ANTHROPIC_API_KEY
        set -e ANTHROPIC_AUTH_TOKEN
      end
      for name in ANTHROPIC_MODEL ANTHROPIC_DEFAULT_OPUS_MODEL ANTHROPIC_DEFAULT_SONNET_MODEL ANTHROPIC_DEFAULT_HAIKU_MODEL ANTHROPIC_DEFAULT_FABLE_MODEL
        if set -q $name; and string match -q 'claude/*' -- $$name
          set -e $name
        end
      end
    ''));
  };
}
