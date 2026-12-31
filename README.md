# claude-mcp-nix

Declarative MCP server registration for Claude Code and the Claude desktop
app, as a home-manager module. Declare a server once; the module asserts it in
each client's config and — the part the usual jq-merge idiom cannot do —
removes it again when the declaration goes.

Extracted 2026-09-04 from `bdelanghe/home`, where `programs/zulip-mcp.nix`
carried its own copy of the registration block. Written against the
[2026-07-28 MCP quickstart](https://modelcontextprotocol.io/docs/2026-07-28/develop/build-server),
whose last step — "add the server to `claude_desktop_config.json`" — is the
imperative step this replaces.

## Use

```nix
{
  inputs.claude-mcp-nix = {
    url = "github:bdelanghe/claude-mcp-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # ... in the home-manager configuration:
  modules = [ claude-mcp-nix.homeManagerModules.default ];
}
```

```nix
programs.claudeMcp = {
  enable = true;
  servers.weather = {
    command = "${weather}/bin/weather-mcp";   # a store path; rebuilds move the client
    targets.claudeDesktop = true;             # Claude Code is on by default
  };
};
```

## What it writes

| client | file | shape |
| --- | --- | --- |
| Claude Code (user scope) | `$CLAUDE_CONFIG_DIR/.claude.json`, or `~/.claude.json` when it is not set | `mcpServers.<name> = { type = "stdio"; command; args; env; }` |
| Claude Desktop | `~/Library/Application Support/Claude/claude_desktop_config.json` | `mcpServers.<name> = { command; args; env; }` |

`configFile` for each is an option; the Claude Code default follows
`home.sessionVariables.CLAUDE_CONFIG_DIR` when the consuming config sets it.

Both files are the client's own hand-maintained state (OAuth, preferences,
servers added with `claude mcp add` or in the app), so they are never
replaced. The module merges under `.mcpServers` and touches only the names it
declares now or wrote before — it records the latter under
`~/.local/state/claude-mcp/<client>.json`. Everything else round-trips.

## What it does not do

- **Secrets.** `env` is written verbatim into plain-text JSON. Wrap the server
  in a launcher that reads the secret at spawn (Keychain, sops, agenix) and
  point `command` at that — the pattern `zulip-mcp.nix` in `bdelanghe/home`
  already follows.
- **Non-stdio transports.** Servers here are local processes. A remote
  `http`/`sse` server has a different shape in both clients and is out of
  scope until one is needed.
- **Restart the desktop app.** It reads the file on launch.

## Checks

`nix flake check` runs the merge against fixtures: a hand-added server
survives, a previously-managed server that is no longer declared is removed,
the operation is idempotent, an absent or empty config file is filled. A second
check runs the activation step as a dry run, which must write nothing. A third
looks at the default path of Claude Code's file.

## Options

| Option | Type | Default |
| --- | --- | --- |
| `programs.claudeMcp.enable` | bool | `false` |
| `programs.claudeMcp.servers.<name>.command` | str | — |
| `programs.claudeMcp.servers.<name>.args` | list of str | `[ ]` |
| `programs.claudeMcp.servers.<name>.env` | attrs of str | `{ }` |
| `programs.claudeMcp.servers.<name>.targets.claudeCode` | bool | `true` |
| `programs.claudeMcp.servers.<name>.targets.claudeDesktop` | bool | `false` |
| `programs.claudeMcp.claudeCode.configFile` | str | `$CLAUDE_CONFIG_DIR/.claude.json`, or `~/.claude.json` when it is not set |
| `programs.claudeMcp.claudeDesktop.enable` | bool | true when any server targets it |
| `programs.claudeMcp.claudeDesktop.configFile` | str | the app's default path |
| `programs.claudeMcp.stateDir` | str | `~/.local/state/claude-mcp` |
