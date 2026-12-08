# omarchy-docked

A fourth workspace layout for [Omarchy](https://omarchy.org): **docked**. It is
Omarchy's tiling layout arranged around a dock.

- Windows tile as they do in the tiling layout.
- The dock stays out along the bottom (or any edge), in a strip of the screen
  the windows stop short of.
- Tiled windows have a titlebar, with the app's icon and buttons to minimize,
  maximize, and close.
- Minimizing folds a window into its dock icon and restoring unfolds it again,
  back into the slot it left.

![A docked workspace: two tiled windows and a floating calculator with titlebars, and the dock along the bottom showing a live preview of the calculator's window](docs/screenshot.png)

Since 4.6 Omarchy's own dock shows on tiled workspaces too, hidden until the
pointer reaches its edge, and only floating windows have titlebars. The docked
layout is for wanting both there all the time. It sits beside Omarchy's
layouts rather than replacing any: `Super + L` cycles a workspace through
tiling, docked, floating, and scrolling.

## Requirements

- Omarchy 4.6 or later, with Hyprland configured in Lua
  (`~/.config/hypr/hyprland.lua`). For Omarchy 4.5, use the commit tagged
  `omarchy-4.5`.
- `omarchy-hyprland-titlebars`, which Omarchy installs.

Developed and tested on Omarchy 4.6.0 with Hyprland 0.57.2, on a laptop with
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
| `Super + L` | Cycle the workspace's layout: tiling, docked, floating, scrolling |
| `Super + Alt + L` | Cycle it the other way |
| `Super + M` | Minimize the window to the dock |
| `Super + Ctrl + M` | Bring back the window minimized last |
| `Super + D` | Show the desktop: minimize everything, and bring it all back |

To use the docked layout on every workspace, choose **Tiling with Dock** under
Appearance > Workspace Layout in the Omarchy menu.

On the dock:

- Click an app to launch it, or to bring its window forward. With several
  windows, clicking again moves on to the next.
- Rest the pointer on an app for its windows, each drawn live. Click one to
  bring that window forward, minimized or not.
- Right-click for the app's windows by name, a new window, pinning, and
  quitting.
- Right-click the apps button for the dock's position, the workspace's
  layout, and when the dock is out on workspaces that are not docked.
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
| `OWN_CONTROLS` | Apps that draw window buttons of their own and get no titlebar, as regular expressions matched against the window class |

Chromium browsers follow Omarchy's own rule: one gets a titlebar only while
its "Use system title bar and borders" setting is on, when it has no frame of
its own.

At the top of `dock/MinimizeEffect.qml`, `duration` is how long a window takes
to fold away or unfold. At the top of `dock/DockWindow.qml`, `magnifyMax` and
`magnifyReach` set how far icons swell under the pointer.

Edits to the `.qml` files take effect after `omarchy restart shell`. Note that
editing files here makes `omarchy plugin update` stop at the conflict; keep
your changes in a fork if you want both.

The dock's pinned apps, position, background, and when it is out on workspaces
that are not docked are Omarchy's own settings:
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

Titlebars come from Omarchy's titlebar plugin, as Omarchy sets it up. Told a
tag through its `workspace_tag` option, the plugin draws only on floating
windows, so `docked.lua` clears that option, which has it draw on every
window, and adds one window rule that takes the titlebar back off tiled
windows that are not on a docked workspace.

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
- **Previews of minimized windows** show the window as it was when it was
  minimized, as an app does not draw while it is hidden.
- **Terminals ghost briefly on restore.** An app does not redraw while it is
  hidden, so the picture can be a moment out of date.
- **A Chromium browser set to use the system title bar** has a titlebar when
  tiled on any workspace, not only a docked one. Omarchy's rule for those
  browsers and this layout's rule cannot both be applied to the same window.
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
