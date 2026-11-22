#!/bin/bash

# Takes out what install.sh set up, and hands the dock and the workspace strip
# back to Omarchy's own. The plugin's folder itself goes with:
#   omarchy plugin remove kira.docked
#
# Workspaces saved as docked fall back to plain tiling: without docked.lua,
# Hyprland does not know the name and tiles them.

set -uo pipefail

ID=kira.docked
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}

# Only links that point into this folder are this plugin's to remove.
unlink_own() {
  local target=$1
  [[ -L $target && $(readlink -f "$target") == "$HERE"/* ]] && rm -f "$target"
}

unlink_own "$CONFIG/hypr/docked.lua"
unlink_own "$CONFIG/hypr/docked-bindings.lua"
for command in "$HERE"/bin/*; do
  unlink_own "$HOME/.local/bin/$(basename "$command")"
done

sed -i '/^-- The docked workspace layout (omarchy-docked)\. It wraps the workspace modes$/d; /^-- the toggles restore, so it loads before them\.$/d; /^require("hypr\.docked")$/d' "$CONFIG/hypr/hyprland.lua" 2>/dev/null
sed -i '/^-- Keys for the docked workspace layout (omarchy-docked)\. Change one below$/d; /^-- this line with o\.rebind\.$/d; /^require("hypr\.docked-bindings")$/d' "$CONFIG/hypr/bindings.lua" 2>/dev/null

MENU="$CONFIG/omarchy/extensions/omarchy-menu.jsonc"
if [[ -f $MENU ]]; then
  sed -i '/^  \/\/ omarchy-docked: the docked workspace layout/,/^  "appearance\.dock": {"when":/d' "$MENU"
fi

rm -f "$CONFIG/omarchy/hooks/post-update.d/docked-upstream-check-hook"
rm -rf "${XDG_DATA_HOME:-$HOME/.local/share}/docked-mode" "${XDG_STATE_HOME:-$HOME/.local/state}/docked-mode"

# Omarchy's own workspace strip goes back where this one was, and disabling
# this plugin turns Omarchy's dock back on.
SHELL_JSON="$CONFIG/omarchy/shell.json"
if [[ -f $SHELL_JSON ]] && ! jq -e '[.bar.layout // {} | .[]? | .[]? | (.id? // .)] | index("omarchy.workspaces") != null' "$SHELL_JSON" >/dev/null 2>&1; then
  omarchy bar put omarchy.workspaces --before "$ID" >/dev/null 2>&1 || omarchy bar put omarchy.workspaces --section left >/dev/null 2>&1
fi
omarchy plugin disable "$ID" >/dev/null 2>&1

hyprctl reload >/dev/null 2>&1
omarchy-restart-shell >/dev/null 2>&1

echo "Removed. To delete the plugin's folder as well: omarchy plugin remove $ID"
