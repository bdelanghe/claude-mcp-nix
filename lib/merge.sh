#!/usr/bin/env bash
# Merge a set of nix-declared MCP servers into a hand-maintained client config.
#
#   merge.sh <config-file> <state-file> <add-json>
#
# <config-file>  the client's own JSON (Claude Code's .claude.json, Claude
#                Desktop's claude_desktop_config.json). Hand-maintained app
#                state — preferences, OAuth, servers added with `claude mcp
#                add` — so it is never replaced, only merged into.
# <state-file>   where this script records which server names IT wrote last
#                time. That record is what makes removal work: a server dropped
#                from the nix declaration is deleted from the config on the next
#                run, and a server this script never wrote is never touched.
#                (The house jq-`*` merge is additive; without this, an undeclared
#                server persists at its old value forever.)
# <add-json>     {"mcpServers": {<name>: <server>, ...}} to assert.
#
# Two writers on one file is the risk; the discipline is that this script only
# ever touches keys under .mcpServers whose names appear in <state-file> or
# <add-json>. Everything else round-trips untouched.
set -euo pipefail

f=$1
state=$2
add=$3
jq=${JQ:-jq}

mkdir -p "$(dirname "$f")" "$(dirname "$state")"
# Missing or empty: jq prints nothing for an empty file and still succeeds.
[ -s "$f" ] || printf '{}\n' > "$f"

prev='[]'
[ -f "$state" ] && prev=$(cat "$state")
names=$("$jq" -c '.mcpServers | keys' <<<"$add")

tmp=$(mktemp "$f.XXXXXX")
"$jq" --argjson add "$add" --argjson prev "$prev" --argjson names "$names" '
  def managed_before: . as $k | $prev  | index($k) != null;
  def declared_now:   . as $k | $names | index($k) != null;
  # Drop only what this script wrote last time and is not declared now.
  .mcpServers |= ((. // {})
                  | with_entries(select((.key | managed_before | not) or (.key | declared_now))))
  | . * $add
' "$f" > "$tmp"
mv "$tmp" "$f"
printf '%s\n' "$names" > "$state"
