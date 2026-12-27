{
  description = "claude-mcp — declarative MCP server registration for Claude Code and Claude Desktop, as a home-manager module";

  # One input, and only for the flake's OWN `checks`. The home-manager module
  # takes `pkgs` from the consuming configuration (it needs jq and bash, both
  # from whatever nixpkgs that config already has), so a consumer that sets
  # `inputs.claude-mcp-nix.inputs.nixpkgs.follows = "nixpkgs"` carries exactly
  # one nixpkgs. Same shape as nori-nix.
  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "aarch64-linux" "x86_64-linux" ];
      forAllSystems =
        f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      homeManagerModules.default = import ./modules/claude-mcp.nix;
      homeManagerModules.claude-mcp = import ./modules/claude-mcp.nix;

      # The merge is the whole risk in this module — it edits a file two
      # programs write — so it is the thing under test. Pure: fixtures in,
      # jq assertions out, no home-manager evaluation needed.
      checks = forAllSystems (pkgs: {
        merge = pkgs.runCommand "claude-mcp-merge-check"
          { nativeBuildInputs = [ pkgs.jq pkgs.bash ]; } ''
          set -euo pipefail
          merge=${./lib/merge.sh}
          cd $TMPDIR

          # 1. A config with a hand-added server and a server this module
          #    wrote last time but no longer declares. Only the latter goes.
          cat > cfg.json <<'EOF'
          {"oauthAccount":{"keep":true},"mcpServers":{"hand":{"command":"h"},"old":{"command":"o"}}}
          EOF
          echo '["old","zulip"]' > state.json
          bash $merge cfg.json state.json \
            '{"mcpServers":{"zulip":{"type":"stdio","command":"/nix/store/z","args":[],"env":{}}}}'
          jq -e '.oauthAccount.keep == true' cfg.json
          jq -e '.mcpServers.hand.command == "h"' cfg.json
          jq -e '.mcpServers | has("old") | not' cfg.json
          jq -e '.mcpServers.zulip.command == "/nix/store/z"' cfg.json
          jq -e '. == ["zulip"]' state.json

          # 2. Idempotent.
          cp cfg.json before.json
          bash $merge cfg.json state.json \
            '{"mcpServers":{"zulip":{"type":"stdio","command":"/nix/store/z","args":[],"env":{}}}}'
          cmp <(jq -S . before.json) <(jq -S . cfg.json)

          # 3. Declaring nothing removes only what was ours.
          bash $merge cfg.json state.json '{"mcpServers":{}}'
          jq -e '.mcpServers == {"hand":{"command":"h"}}' cfg.json
          jq -e '. == []' state.json

          # 4. No config file yet (first run on a machine): created, not errored.
          bash $merge fresh/cfg.json fresh/state.json '{"mcpServers":{"a":{"command":"x"}}}'
          jq -e '.mcpServers.a.command == "x"' fresh/cfg.json

          # 5. An empty config file is treated like a missing one.
          : > empty.json
          bash $merge empty.json empty-state.json '{"mcpServers":{"a":{"command":"x"}}}'
          jq -e '.mcpServers.a.command == "x"' empty.json

          touch $out
        '';
      });
    };
}
