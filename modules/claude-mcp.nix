{ config, lib, pkgs, ... }:

let
  cfg = config.programs.claudeMcp;
  inherit (lib) mkOption mkEnableOption mkIf types filterAttrs mapAttrs any attrValues;

  # One declaration, two renderings. Claude Code tags each entry with a
  # transport (`type`); Claude Desktop's schema is the older command/args/env
  # shape with no `type` key, and it rejects nothing, but there is no reason
  # to hand it a key it does not read.
  forClaudeCode = s: { type = "stdio"; inherit (s) command args env; };
  forClaudeDesktop = s: { inherit (s) command args env; };

  serversFor = target: filterAttrs (_: s: s.targets.${target}) cfg.servers;

  renderJSON = render: servers:
    builtins.toJSON { mcpServers = mapAttrs (_: render) servers; };

  merge = "${./../lib/merge.sh}";

  # The activation for one target. Runs after writeBoundary like every other
  # merge-into-app-state script in the consuming config (claude-plugins,
  # claude-desktop): the launchers it points at must exist in the store first.
  # `env`, because after $DRY_RUN_CMD a bare JQ=... would be read as a command.
  activationFor = { file, state, json }:
    config.lib.dag.entryAfter [ "writeBoundary" ] ''
      $DRY_RUN_CMD ${pkgs.coreutils}/bin/env JQ=${pkgs.jq}/bin/jq ${pkgs.bash}/bin/bash ${merge} \
        ${lib.escapeShellArg file} ${lib.escapeShellArg state} ${lib.escapeShellArg json}
    '';

  serverType = types.submodule ({ name, ... }: {
    options = {
      command = mkOption {
        type = types.str;
        example = lib.literalExpression ''"''${launcher}/bin/zulip-mcp"'';
        description = ''
          Absolute path of the server executable — normally a store path, so
          a rebuild moves the client with it. Secrets do not belong in `env`
          (it is written verbatim into a plain-text config); wrap the server
          in a launcher that reads them at spawn (Keychain, sops, agenix).
        '';
      };
      args = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Arguments passed to `command`.";
      };
      env = mkOption {
        type = types.attrsOf types.str;
        default = { };
        description = "Non-secret environment for the server process.";
      };
      targets = {
        claudeCode = mkOption {
          type = types.bool;
          default = true;
          description = "Register `${name}` with Claude Code (user scope).";
        };
        claudeDesktop = mkOption {
          type = types.bool;
          default = false;
          description = "Register `${name}` with the Claude desktop app.";
        };
      };
    };
  });
in
{
  options.programs.claudeMcp = {
    enable = mkEnableOption "declarative MCP server registration for Claude Code and Claude Desktop";

    servers = mkOption {
      type = types.attrsOf serverType;
      default = { };
      example = lib.literalExpression ''
        {
          weather = {
            command = "''${weather}/bin/weather-mcp";
            targets.claudeDesktop = true;
          };
        }
      '';
      description = ''
        MCP servers to assert in the clients' configs, keyed by the name the
        client shows. Only these names are ever written or removed; servers
        added by hand (`claude mcp add`, the desktop UI) are left alone.
      '';
    };

    claudeCode = {
      configFile = mkOption {
        type = types.str;
        default =
          let dir = config.home.sessionVariables.CLAUDE_CONFIG_DIR or config.home.homeDirectory;
          in "${dir}/.claude.json";
        defaultText = lib.literalExpression ''"''${CLAUDE_CONFIG_DIR or ~}/.claude.json"'';
        description = ''
          Claude Code's user-scope state file, where `mcpServers` lives.
          Follows `home.sessionVariables.CLAUDE_CONFIG_DIR` when the
          consuming config sets it, so this needs no repetition. Without it
          Claude Code reads `~/.claude.json`, beside `~/.claude`, not in it.
        '';
      };
    };

    claudeDesktop = {
      enable = mkOption {
        type = types.bool;
        default = any (s: s.targets.claudeDesktop) (attrValues cfg.servers);
        defaultText = "true when any server targets it";
        description = ''
          Whether to touch the desktop app's config at all. Defaults on when
          a server asks for it. Turning this off after servers were written
          leaves them in place — remove them in the app, or set the servers'
          `targets.claudeDesktop = false` for one switch first, which is the
          path that cleans up.
        '';
      };
      configFile = mkOption {
        type = types.str;
        default = "${config.home.homeDirectory}/Library/Application Support/Claude/claude_desktop_config.json";
        description = "The desktop app's config file (Electron's default location; not ours to move).";
      };
    };

    stateDir = mkOption {
      type = types.str;
      default = "${config.xdg.stateHome}/claude-mcp";
      defaultText = lib.literalExpression ''"''${config.xdg.stateHome}/claude-mcp"'';
      description = ''
        Where the module records which server names it wrote to each client,
        so a server dropped from `servers` is removed on the next switch
        instead of persisting at its old value.
      '';
    };
  };

  config = mkIf cfg.enable {
    home.activation.claudeMcpClaudeCode = activationFor {
      file = cfg.claudeCode.configFile;
      state = "${cfg.stateDir}/claude-code.json";
      json = renderJSON forClaudeCode (serversFor "claudeCode");
    };

    home.activation.claudeMcpClaudeDesktop = mkIf cfg.claudeDesktop.enable (activationFor {
      file = cfg.claudeDesktop.configFile;
      state = "${cfg.stateDir}/claude-desktop.json";
      json = renderJSON forClaudeDesktop (serversFor "claudeDesktop");
    });
  };
}
