#!/bin/bash

# Sets up the parts of the docked layout that a shell plugin cannot bring with
# it: the Hyprland side, the commands, the menu entry, and the update check.
# Run it from the plugin's folder after `omarchy plugin add`, and again after
# `omarchy plugin update kira.docked`; it only does what is not done already.
#
# Everything is linked rather than copied, so updating the plugin updates all
# of it, and uninstall.sh takes it out again.

set -euo pipefail

ID=kira.docked
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
PLUGIN_DIR="$CONFIG/omarchy/plugins/$ID"

say() { printf '%s\n' "$*"; }
fail() {
  say "install.sh: $*" >&2
  exit 1
}

command -v omarchy-shell >/dev/null || fail "this needs Omarchy (omarchy-shell was not found)"
[[ -f $CONFIG/hypr/hyprland.lua ]] || fail "this needs Omarchy's Lua Hyprland config ($CONFIG/hypr/hyprland.lua was not found)"

# The shell loads the dock and the workspace strip from its plugins folder, so
# that is where this has to live.
if [[ $HERE != "$PLUGIN_DIR" ]]; then
  fail "run this from $PLUGIN_DIR. Install the plugin first with:
  omarchy plugin add https://github.com/kira-1011/omarchy-docked.git"
fi

# A file of your own in the way is kept, beside the link that replaces it.
link() {
  local source=$1 target=$2
  mkdir -p "$(dirname "$target")"
  if [[ -e $target && ! -L $target ]]; then
    mv "$target" "$target.bak.$(date +%s)"
    say "  kept your $target as a .bak beside it"
  fi
  ln -sfn "$source" "$target"
}

say "Hyprland"
link "$HERE/hypr/docked.lua" "$CONFIG/hypr/docked.lua"
link "$HERE/hypr/docked-bindings.lua" "$CONFIG/hypr/docked-bindings.lua"

# docked.lua wraps the workspace modes the toggles restore, so it has to be
# required before them.
HYPRLAND="$CONFIG/hypr/hyprland.lua"
if ! grep -q 'require("hypr.docked")' "$HYPRLAND"; then
  grep -q '^require("default.hypr.toggles")' "$HYPRLAND" ||
    fail "could not find require(\"default.hypr.toggles\") in $HYPRLAND. Add this line above wherever Omarchy's toggles are loaded, then run this again:
  require(\"hypr.docked\")"

  # Above the toggles line and any comment that sits on top of it, so that
  # comment stays with the line it is about.
  awk '
    { lines[NR] = $0 }
    /^require\("default\.hypr\.toggles"\)/ && !at { at = NR }
    END {
      while (at > 1 && lines[at - 1] ~ /^--/) at--
      for (i = 1; i <= NR; i++) {
        if (i == at) {
          print "-- The docked workspace layout (omarchy-docked). It wraps the workspace modes"
          print "-- the toggles restore, so it loads before them."
          print "require(\"hypr.docked\")"
          print ""
        }
        print lines[i]
      }
    }
  ' "$HYPRLAND" >"$HYPRLAND.tmp" && mv "$HYPRLAND.tmp" "$HYPRLAND"
fi

BINDINGS="$CONFIG/hypr/bindings.lua"
touch "$BINDINGS"
if ! grep -q 'require("hypr.docked-bindings")' "$BINDINGS"; then
  printf '\n-- Keys for the docked workspace layout (omarchy-docked). Change one below\n-- this line with o.rebind.\nrequire("hypr.docked-bindings")\n' >>"$BINDINGS"
fi

say "Commands"
for command in "$HERE"/bin/*; do
  chmod +x "$command"
  link "$command" "$HOME/.local/bin/$(basename "$command")"
done

say "Menu"
MENU="$CONFIG/omarchy/extensions/omarchy-menu.jsonc"
mkdir -p "$(dirname "$MENU")"
[[ -f $MENU ]] || printf '{\n}\n' >"$MENU"
if ! grep -q '"appearance.workspace-layout.docked"' "$MENU"; then
  # The entries go in before the brace that closes the file.
  last=$(grep -n '^}[[:space:]]*$' "$MENU" | tail -n 1 | cut -d: -f1)
  [[ -n $last ]] || fail "could not find the closing brace of $MENU"
  sed -i "$((last - 1))r $HERE/menu/omarchy-menu.jsonc" "$MENU"
fi

say "Update check"
mkdir -p "$CONFIG/omarchy/hooks/post-update.d"
install -m 755 "$HERE/hooks/post-update" "$CONFIG/omarchy/hooks/post-update.d/docked-upstream-check-hook"
"$HERE/bin/docked-upstream-check" >/dev/null 2>&1 || {
  # Exit 2 is no baseline yet; 1 is Omarchy having moved on, which is for the
  # user to look at, not to paper over.
  (( $? == 2 )) && "$HERE/bin/docked-upstream-check" --accept >/dev/null
}

say "Shell"
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
for (( attempt = 0; attempt < 40; attempt++ )); do
  omarchy-plugin-list --json 2>/dev/null | jq -e --arg id "$ID" 'any(.[]; .id == $id)' >/dev/null && break
  sleep 0.05
done

# This plugin's workspace strip takes the place of Omarchy's, where it is on
# the bar. Enabling the plugin turns Omarchy's dock off for this one.
SHELL_JSON="$CONFIG/omarchy/shell.json"
on_bar() {
  [[ -f $SHELL_JSON ]] && jq -e --arg id "$1" '[.bar.layout // {} | .[]? | .[]? | (.id? // .)] | index($id) != null' "$SHELL_JSON" >/dev/null 2>&1
}
omarchy plugin enable "$ID" >/dev/null
if on_bar omarchy.workspaces; then
  omarchy bar move "$ID" --before omarchy.workspaces >/dev/null 2>&1 || true
  omarchy plugin disable omarchy.workspaces >/dev/null
fi

# Hyprland reads its config again on its own; the shell holds on to plugin
# code until it is restarted.
hyprctl reload >/dev/null 2>&1 || true
omarchy-restart-shell >/dev/null 2>&1 || say "  restart the shell yourself: omarchy restart shell"

cat <<'DONE'

Installed. Press Super + L on a workspace to cycle it to the docked layout, or
choose "Tiling with Dock" under Appearance > Workspace Layout to make it the
layout of every workspace.
DONE
