# omarchy-docked

A fourth workspace layout for [Omarchy](https://omarchy.org): **docked**. It is
Omarchy's tiling layout with the two things Omarchy otherwise keeps for
floating workspaces, a dock and titlebar buttons.

- Windows tile as they do in the tiling layout.
- Each window has a titlebar with minimize, maximize, and close.
- A dock sits along the bottom (or any edge) in a strip of its own, with
  pinned and running apps.
- Minimizing folds a window into its dock icon and restoring unfolds it again,
  back into the slot it left.

It sits beside Omarchy's own layouts rather than replacing any of them:
`Super + L` cycles a workspace through tiling, docked, scrolling, and floating.

## Requirements

- Omarchy 4.5 or later, with Hyprland configured in Lua
  (`~/.config/hypr/hyprland.lua`).
- `omarchy-hyprland-titlebars`, which Omarchy installs for its floating
  layout.

Developed and tested on Omarchy 4.5.0 with Hyprland 0.56.2, on a laptop with
one external monitor. See [Limits](#limits).

## Install

```bash
omarchy plugin add https://github.com/kira-1011/omarchy-docked.git --enable
~/.config/omarchy/plugins/kira.docked/install.sh
```

The first command brings in the shell plugin: the dock and the workspace
strip. The second sets up what a shell plugin cannot bring with it:

- `~/.config/hypr/docked.lua`, required from your `hyprland.lua`
- the key bindings below, required from your `bindings.lua`
- the `docked-*` commands in `~/.local/bin`
- a "Tiling with Dock" entry under Appearance > Workspace Layout
- a check, after `omarchy update`, for changes to the Omarchy files this is
  built on

These are links into the plugin's folder, not copies. A file of your own that
is in the way is kept beside the link as a `.bak`.

## Use

| Key | Does |
| --- | --- |
| `Super + L` | Cycle the workspace's layout: tiling, docked, scrolling, floating |
| `Super + Alt + L` | Cycle it the other way |
| `Super + M` | Minimize the window to the dock |
| `Super + Ctrl + M` | Bring back the window minimized last |
| `Super + D` | Show the desktop: minimize everything, and bring it all back |

To use the docked layout on every workspace, choose **Tiling with Dock** under
Appearance > Workspace Layout in the Omarchy menu.

On the dock:

- Click an app to launch it, or to bring its window forward. With several
  windows, clicking again moves on to the next.
- Right-click for the app's windows, a new window, pinning, and quitting.
- Right-click the apps button for the dock's position and auto-hide.
- A dot under an icon is a window: in the accent color for one that is
  minimized.
- An app that asks for attention hops and wears a badge until you look at it.

To change a key, rebind it in `~/.config/hypr/bindings.lua` below the line
that requires `hypr.docked-bindings`.

## Settings

At the top of `hypr/docked.lua`:

| Setting | For |
| --- | --- |
| `BAR_HEIGHT`, `BUTTON_SIZE` | The titlebar's height and the size of its buttons |
| `SHOW_TITLE` | Whether a titlebar names its app |
| `OWN_CONTROLS` | Apps that draw window buttons of their own and get no titlebar, by window class |

At the top of `dock/MinimizeEffect.qml`, `duration` is how long a window takes
to fold away or unfold. At the top of `dock/DockWindow.qml`, `magnifyMax` and
`magnifyReach` set how far icons swell under the pointer.

Edits to the `.qml` files take effect after `omarchy restart shell`. Note that
editing files here makes `omarchy plugin update` stop at the conflict; keep
your changes in a fork if you want both.

The dock's pinned apps, position, and auto-hide are Omarchy's own settings:
`omarchy dock --help`.

## How it works

Omarchy applies a workspace's layout through `o.workspace_mode`, and saves it
per workspace under `~/.local/state/omarchy/workspace-layouts`. `docked.lua`
wraps that function. A docked workspace is passed on as tiling, and remembered
so that its windows get titlebars. The saved files name the layout `docked`,
which is where the dock and the commands read it from.

The dock and the workspace strip are copies of Omarchy's own, changed to know
the layout. The dock shows on docked workspaces and keeps its strip of the
screen there, and the workspace strip draws an icon for the layout.

Titlebars come from Omarchy's titlebar plugin. It draws only on floating
windows while its `workspace_tag` option is set, so `docked.lua` clears that
option and scopes titlebars with a window rule instead.

Hyprland cannot bend a window, so the fold is a picture: one frame of the
window is captured, shown over it, and cut into strips that are each squeezed
towards the dock, while the real window is tucked away underneath.

## Limits

- **Monitors.** Run on a laptop screen with one external monitor attached:
  the dock and the workspace strip appear on both. Other arrangements are
  untested. If the dock is ever missing where it should be,
  `omarchy-shell omarchy.dock state` prints what it makes of each screen.
- **Dock position.** The fold is tested with the dock at the bottom and on the
  left. Top and right use the same code and are untested.
- **Returning to a slot** is exact when one window took over the minimized
  window's space. When several share it, the window comes back beside the one
  holding most of it: the tiling layout cannot split a group of windows.
- **Terminals ghost briefly on restore.** An app does not redraw while it is
  hidden, so the picture can be a moment out of date.
- **No app icon in the titlebar.** The titlebar plugin draws text only.
- **Copies do not follow Omarchy.** When Omarchy changes its dock, workspace
  strip, or workspace modes, this does not pick the change up by itself.
  `docked-upstream-check` says when that has happened, and `--diff` shows
  what changed.
- **Touch.** Dragging a tiled window's titlebar with a finger floats it; that
  is the titlebar plugin's behavior.

## Update

```bash
omarchy plugin update kira.docked
~/.config/omarchy/plugins/kira.docked/install.sh
omarchy restart shell
```

## Uninstall

```bash
~/.config/omarchy/plugins/kira.docked/uninstall.sh
omarchy plugin remove kira.docked
```

Omarchy's own dock and workspace strip come back. Workspaces saved as docked
fall back to plain tiling.

## License

MIT. See [LICENSE](LICENSE).

The dock (`dock/`) and the workspace strip (`workspaces/`) are modified copies
of Omarchy's own, and `hypr/docked.lua` and the commands in `bin/` follow
Omarchy's workspace modes and layout commands. Omarchy is copyright David
Heinemeier Hansson and released under the same license, which is why both
names are on it.
