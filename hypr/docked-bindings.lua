-- Keys for the docked workspace layout (hypr/docked.lua). install.sh has
-- ~/.config/hypr/bindings.lua require this file; change a key there, after
-- the require, with o.rebind, rather than here, so an update does not undo it.

local bin = os.getenv("HOME") .. "/.local/bin/"

-- These replace Omarchy's layout cycle and minimize with ones that know the
-- docked layout; the cycle runs tiling, docked, floating, scrolling.
o.rebind("SUPER + L", "Cycle workspace layout", bin .. "docked-layout-cycle")
o.rebind("SUPER + ALT + L", "Cycle workspace layout back", bin .. "docked-layout-cycle back")
o.rebind("XF86Display", "Cycle workspace layout", bin .. "docked-layout-cycle")
o.rebind("SUPER + M", "Minimize window to the dock", bin .. "docked-window-minimize")

-- Bring back the window minimized last, the other half of Super + M.
o.bind("SUPER + CTRL + M", "Restore last minimized window", bin .. "docked-window-restore")

-- Show the desktop: minimize everything on the workspace, and bring it back.
o.bind("SUPER + D", "Show desktop", bin .. "docked-show-desktop")
