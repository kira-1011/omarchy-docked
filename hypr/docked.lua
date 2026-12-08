-- The "docked" workspace mode: Omarchy's tiling (dwindle) layout, with a dock
-- that keeps a strip of the screen to itself and titlebars on the tiled windows.
--
-- Omarchy's o.workspace_mode knows dwindle, scrolling, and floating. This wraps
-- it: a docked workspace is handed on as dwindle, and remembered here so its
-- windows get titlebars. The mode is saved in the same per-workspace files
-- Omarchy writes (~/.local/state/omarchy/workspace-layouts), which is where the
-- dock (~/.config/omarchy/plugins/kira.docked) and the scripts read it from:
--   ~/.local/bin/docked-layout-cycle     cycles the modes, docked included
--   ~/.local/bin/docked-window-minimize  folds a window into the dock
--
-- Has to load before default.hypr.toggles, which runs the saved modes.

local workspace_modes = require("default.hypr.workspace-modes")
local paths = require("default.hypr.paths")

-- Windows on docked workspaces carry this tag.
--
-- Omarchy sets titlebars up for floating windows: its titlebar plugin, told a
-- tag through workspace_tag, draws only on floating windows that carry it. For
-- tiled ones on a docked workspace that option is cleared, which has the plugin
-- draw on every window, and a window rule takes the titlebar back off the
-- tiled windows that are not on a docked workspace (see scope_titlebars).
local TITLEBAR_TAG = "docked-titlebar"
local MINIMIZE = paths.home .. "/.local/bin/docked-window-minimize"

-- Omarchy's own are 30 and 20. A button has to fit inside the bar.
local BAR_HEIGHT = 32
local BUTTON_SIZE = 26

-- Apps that draw window buttons of their own, as regular expressions matched
-- against the whole window class (find one with: hyprctl clients). They join
-- the apps Omarchy already gives no titlebar, on every kind of workspace, so
-- the buttons are not there twice; Super + M still minimizes them.
local OWN_CONTROLS = {
  "org\\.telegram\\.desktop.*",
}

if #OWN_CONTROLS > 0 and o.self_framed_apps then
  o.self_framed_apps = "(?:" .. o.self_framed_apps .. "|" .. table.concat(OWN_CONTROLS, "|") .. ")"
end

-- Omarchy's mark on a window its floating mode floated, which it tiles again
-- once the window is on a tiled workspace. A tiled window is floated the same
-- way while it is minimized (see o.docked_minimize).
local FLOATED_TAG = "omarchy-mode-floated"

-- Every mode as saved, docked included, since Omarchy's side only ever hears
-- dwindle for those.
local modes = {}
local default_mode = nil

local function tiled(mode)
  return mode == "docked" and "dwindle" or mode
end

local function docked(id)
  return (modes[tostring(id)] or default_mode) == "docked"
end

-- Special and named workspaces report an id below 1, and a window there keeps
-- what it arrived with, as it does for Omarchy's floating mode. The workspace
-- is passed in when a window is still on its way to it.
local function sync(window, workspace)
  local id = tonumber(workspace and workspace.id or (window.workspace and window.workspace.id))
  if not id or id < 1 then
    return
  end

  hl.dispatch(hl.dsp.window.tag({ tag = (docked(id) and "+" or "-") .. TITLEBAR_TAG, window = window }))
end

local function sync_all(windows)
  for _, window in ipairs(windows) do
    sync(window)
  end
end

-- Omarchy adds the titlebar's buttons. As it does, they are given this file's
-- size, and minimize is pointed at the script that folds the window into the
-- dock and remembers where it sat. The plugin cannot take a button back, so
-- this is done on their way in.
local function hook_buttons()
  local bars = hl.plugin.hyprbars
  if not bars then
    return
  end

  bars.raw_add_button = bars.raw_add_button or bars.add_button
  bars.add_button = function(button)
    button.size = BUTTON_SIZE
    if type(button.action) == "string" and button.action:find("^omarchy%-hyprland%-window%-minimize ") then
      button.action = MINIMIZE .. " %WINDOW%"
    end

    return bars.raw_add_button(button)
  end
end

local function theme_colors()
  local colors = {}
  local file = io.open(paths.home .. "/.local/state/omarchy/current/theme/colors.toml", "r")

  if file then
    for line in file:lines() do
      local key, value = line:match('^%s*([%w_]+)%s*=%s*"#(%x%x%x%x%x%x)"')
      if key then
        colors[key] = "#" .. value
      end
    end

    file:close()
  end

  local background = colors.background or "#1a1b26"
  local titlebar = colors.lighter_background
  if not titlebar or titlebar == background then
    titlebar = colors.selection or background
  end

  return { foreground = colors.foreground or "#c0caf5", titlebar = titlebar }
end

-- The dock draws a titlebar on the picture it folds a minimized window into,
-- and reads how one looks from here: the sizes above, and the colors Omarchy
-- takes from the theme for it.
local function publish_titlebar()
  local colors = theme_colors()
  local dir = paths.state_home .. "/docked-mode"
  os.execute("mkdir -p '" .. dir:gsub("'", "'\\''") .. "'")
  local file = io.open(dir .. "/titlebar.json", "w")
  if not file then
    return
  end

  file:write(string.format(
    '{"height":%d,"button":%d,"padding":10,"buttonPadding":8,"color":"%s","text":"%s","icons":["×","◫","□","−"]}\n',
    BAR_HEIGHT, BUTTON_SIZE, colors.titlebar, colors.foreground
  ))
  file:close()
end

-- Run once Omarchy has set the titlebars up, which it does on every load of
-- the config. The rule needs the plugin loaded, as the effect it sets is the
-- plugin's, and without the rule a plugin with no workspace_tag draws on every
-- window, so the two are only ever set together.
--
-- The rule takes the titlebar off a window that is tiled and not on a docked
-- workspace. Floating windows are left to Omarchy, as are the apps it gives no
-- titlebar: Hyprland keeps one value per plugin effect and, when a window
-- changes, runs only the rules that match on what changed, so a second rule
-- setting this for the same window would be undone the next time the window
-- floated or changed workspace. The rule is kept off those apps for that
-- reason, not only to save the work.
local function scope_titlebars()
  if not hl.plugin.hyprbars then
    return
  end

  hl.window_rule({
    name = "docked-titlebar",
    match = {
      float = false,
      tag = "negative:" .. TITLEBAR_TAG,
      class = o.self_framed_apps and ("negative:" .. o.self_framed_apps) or nil,
    },
    ["hyprbars:no_bar"] = true,
  })

  hl.config({ plugin = { hyprbars = { workspace_tag = "", bar_height = BAR_HEIGHT } } })
end

hook_buttons()

local workspace_mode = o.workspace_mode

function o.workspace_mode(spec)
  if spec.default then
    default_mode = spec.default
    workspace_mode({ default = tiled(spec.default) })
    return
  end

  local workspace = tostring(spec.workspace)
  modes[workspace] = spec.mode

  workspace_mode({ workspace = spec.workspace, mode = tiled(spec.mode) })
  sync_all(hl.get_workspace_windows(workspace))
end

-- Runs once every saved mode has loaded, and brings the open windows in line
-- with the modes as they now stand.
local apply = workspace_modes.apply

function workspace_modes.apply()
  apply()
  scope_titlebars()
  publish_titlebar()
  sync_all(hl.get_windows())

  -- A window coming back from the dock is brought in unseen while a picture
  -- of it unfolds out of its dock icon, and the dock tags it for that long.
  -- Added here, after the other rules, so no rule setting an app's opacity
  -- comes after it and shows the window early.
  hl.window_rule({
    name = "docked-restoring",
    match = { tag = "docked-restoring" },
    opacity = "0.0 override 0.0 override 0.0 override",
  })
end

hl.on("window.open", function(window)
  sync(window)
end)

local function find_window(address)
  for _, window in ipairs(hl.get_windows()) do
    if window.address == address then
      return window
    end
  end
end

local function tagged(window, tag)
  for _, own in ipairs(window.tags or {}) do
    if own == tag then
      return true
    end
  end

  return false
end

-- A window floated for the time it was minimized tiles again when it comes
-- back to a workspace that tiles. Omarchy's own watch does the same when it is
-- running; this does not count on it.
local function tile_again(window, workspace)
  local id = tonumber(workspace and workspace.id or (window.workspace and window.workspace.id))
  local mode = id and (modes[tostring(id)] or default_mode)
  if not id or id < 1 or mode == "floating" then
    return
  end

  local now = find_window(window.address)
  if now and now.floating and not now.pinned and tagged(now, FLOATED_TAG) then
    hl.dispatch(hl.dsp.window.tag({ tag = "-" .. FLOATED_TAG, window = now }))
    hl.dispatch(hl.dsp.window.float({ action = "off", window = now }))
  end
end

-- A move is still being committed when this fires, so let it land first.
hl.on("window.move_to_workspace", function(window, workspace)
  hl.timer(function()
    sync(window, workspace)
    tile_again(window, workspace)
  end, { type = "oneshot", timeout = 1 })
end)

-- What the dock and the scripts ask of Hyprland, through hyprctl eval.

-- Hyprland moves the pointer to the middle of a window it focuses or carries
-- to another workspace, which suits the keyboard. These are asked for with the
-- pointer, on the dock or a titlebar, so it is left where it is: the setting
-- that stops it is put back as it was before anything else can see it.
local function quietly(run)
  local warps = hl.get_config("cursor.no_warps") == true
  hl.config({ cursor = { no_warps = true } })
  pcall(run)
  hl.config({ cursor = { no_warps = warps } })
end

-- Where a tiled window sat when it was minimized, kept on the window as a tag
-- so it outlasts a config reload and goes when the window does:
-- docked-slot-<workspace>-<x>-<y>-<width>-<height>.
local SLOT_TAG = "docked-slot-"

local function forget_slot(window)
  for _, tag in ipairs(window.tags or {}) do
    if tag:sub(1, #SLOT_TAG) == SLOT_TAG then
      hl.dispatch(hl.dsp.window.tag({ tag = "-" .. tag, window = window }))
    end
  end
end

local function slot_of(window)
  for _, tag in ipairs(window.tags or {}) do
    local workspace, x, y, width, height = tag:match("^" .. SLOT_TAG:gsub("%-", "%%-") .. "(%d+)%-(%-?%d+)%-(%-?%d+)%-(%d+)%-(%d+)$")
    if workspace then
      return { workspace = tonumber(workspace), x = tonumber(x), y = tonumber(y), width = tonumber(width), height = tonumber(height) }
    end
  end
end

-- The tiled window that took over a slot when its window left, and the side
-- of it the slot was on. Dwindle hands a departing window's space to what it
-- was split from, so that neighbor now covers the slot, with the slot along
-- one of its edges. Splitting it on that side puts the window back.
local function host_of(slot, workspace, except)
  local best, covered = nil, 0

  for _, window in ipairs(hl.get_workspace_windows(tostring(workspace))) do
    if window.address ~= except and not window.floating and (window.fullscreen or 0) == 0 and window.at and window.size then
      local left = math.max(slot.x, window.at.x)
      local right = math.min(slot.x + slot.width, window.at.x + window.size.x)
      local top = math.max(slot.y, window.at.y)
      local bottom = math.min(slot.y + slot.height, window.at.y + window.size.y)
      local area = math.max(0, right - left) * math.max(0, bottom - top)
      if area > covered then
        best, covered = window, area
      end
    end
  end

  if not best then
    return
  end

  local side
  if slot.height >= best.size.y * 0.8 then
    side = (slot.x + slot.width / 2) < (best.at.x + best.size.x / 2) and "l" or "r"
  else
    side = (slot.y + slot.height / 2) < (best.at.y + best.size.y / 2) and "u" or "d"
  end

  return best, side
end

-- Minimized windows wait on a special workspace, which would tile them: each
-- one resized to share it, and again as others come and go, with every app
-- laying itself out afresh for nobody to see. A tiled window is floated at
-- the size it has instead, so it comes back as it left.
-- The box is where the window sits, for when that cannot be read off the
-- window: its own numbers lag behind a layout that has just changed.
local function tuck_away(window, workspace, box)
  if not window.floating and (window.fullscreen or 0) == 0 and window.size and window.at then
    -- Read before the window floats: these follow the window as it changes.
    box = box or { x = window.at.x, y = window.at.y, width = window.size.x, height = window.size.y }
    forget_slot(window)
    hl.dispatch(hl.dsp.window.tag({
      tag = string.format("+%s%d-%d-%d-%d-%d", SLOT_TAG, tonumber(workspace) or 0, box.x, box.y, box.width, box.height),
      window = window,
    }))
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. FLOATED_TAG, window = window }))
    hl.dispatch(hl.dsp.window.float({ action = "on", window = window }))
    hl.dispatch(hl.dsp.window.resize({ x = box.width, y = box.height, relative = false, window = window }))
    hl.dispatch(hl.dsp.window.move({ x = box.x, y = box.y, relative = false, window = window }))
  end

  hl.dispatch(hl.dsp.window.move({ workspace = "special:minimized", follow = false, window = window }))
end

function o.docked_minimize(address, workspace)
  local window = find_window(address)
  if not window then
    return
  end

  quietly(function()
    tuck_away(window, workspace)
    -- Focus would otherwise stay with the minimized window, and the next
    -- window opened would join it on the hidden workspace.
    hl.dispatch(hl.dsp.focus({ workspace = tostring(workspace) }))
  end)
end

-- Two tiled windows that were split from each other sit side by side or one
-- over the other, edge to edge, and make one rectangle between them.
local function split_from_each_other(a, b)
  local near = 80
  local stacked = math.abs(a.x - b.x) <= 2 and math.abs(a.width - b.width) <= 2
    and (math.abs(a.y + a.height - b.y) <= near or math.abs(b.y + b.height - a.y) <= near)
  local beside = math.abs(a.y - b.y) <= 2 and math.abs(a.height - b.height) <= 2
    and (math.abs(a.x + a.width - b.x) <= near or math.abs(b.x + b.width - a.x) <= near)
  return stacked or beside
end

-- Minimizes every window on a workspace, for Super + D. Each is tagged with
-- its turn, and they come back in the opposite order.
--
-- The order matters for the tiled ones. A window goes back where it sat when
-- one window took its space over, so each one sent off is one whose space a
-- single neighbor takes: one of a pair split from each other. Its neighbor
-- then counts as holding the space of both, and the next is chosen the same
-- way. Their boxes are worked out here as they go, as Hyprland's own lag
-- behind a layout that is still changing.
function o.docked_show_desktop(workspace)
  local tiles, others = {}, {}
  for _, window in ipairs(hl.get_workspace_windows(tostring(workspace))) do
    if not window.floating and (window.fullscreen or 0) == 0 and window.at and window.size then
      table.insert(tiles, { window = window, x = window.at.x, y = window.at.y, width = window.size.x, height = window.size.y })
    else
      table.insert(others, window)
    end
  end

  local turn = 0
  local function send(window, box)
    turn = turn + 1
    hl.dispatch(hl.dsp.window.tag({ tag = string.format("+docked-show-desktop-%d-%d", tonumber(workspace) or 0, turn), window = window }))
    hl.dispatch(hl.dsp.window.tag({ tag = "+omarchy-minimized-from-" .. tostring(workspace), window = window }))
    tuck_away(window, workspace, box)
  end

  quietly(function()
    for _, window in ipairs(others) do
      send(window)
    end

    while #tiles > 0 do
      local leaving, staying = #tiles, nil
      for i = 1, #tiles do
        for j = 1, #tiles do
          if i ~= j and split_from_each_other(tiles[i], tiles[j]) then
            leaving, staying = i, j
            break
          end
        end
        if staying then
          break
        end
      end

      local tile = tiles[leaving]
      send(tile.window, tile)

      if staying then
        local keeper = tiles[staying]
        local right = math.max(keeper.x + keeper.width, tile.x + tile.width)
        local bottom = math.max(keeper.y + keeper.height, tile.y + tile.height)
        keeper.x, keeper.y = math.min(keeper.x, tile.x), math.min(keeper.y, tile.y)
        keeper.width, keeper.height = right - keeper.x, bottom - keeper.y
      end
      table.remove(tiles, leaving)
    end

    hl.dispatch(hl.dsp.focus({ workspace = tostring(workspace) }))
  end)
end

-- Brings a window to a workspace, focused and on top. One that was tiled
-- there when it was minimized goes back where it sat: the neighbor that took
-- over its space is split again on the side the window was on, in the
-- proportion it had. That is exact when one window took the space over. When
-- several share it, the window is put beside the one holding most of it, as
-- dwindle cannot split a group of windows. On any other workspace it is tiled
-- wherever the layout puts it.
function o.docked_restore(address, workspace)
  local window = find_window(address)
  if not window then
    return
  end

  local id = tonumber(workspace)
  local mode = modes[tostring(workspace)] or default_mode
  local slot = slot_of(window)
  local was_tiled = window.floating and tagged(window, FLOATED_TAG)
  forget_slot(window)

  quietly(function()
    hl.dispatch(hl.dsp.window.move({ workspace = tostring(workspace), window = window }))

    if was_tiled and mode ~= "floating" and id and id >= 1 then
      local host, side
      if slot and slot.workspace == id then
        host, side = host_of(slot, id, address)
      end

      -- How much of the neighbor the slot took, along the way they are split,
      -- read before the neighbor is split again.
      local share
      if host then
        local across = side == "l" or side == "r"
        local whole = across and host.size.x or host.size.y
        -- A window's share of a split includes the gap around it and, when
        -- they are stacked, its titlebar, which its own size leaves out.
        local gap = hl.get_config("general.gaps_in")
        local around = (type(gap) == "number" and gap or 5) * 2
        if not across and docked(id) then
          around = around + BAR_HEIGHT
        end
        share = whole > 0 and ((across and slot.width or slot.height) + around) / (whole + around) or nil

        -- The next window tiled splits the focused one, on the side asked for.
        hl.dispatch(hl.dsp.focus({ window = host }))
        hl.dispatch(hl.dsp.layout("preselect " .. side))
      end

      hl.dispatch(hl.dsp.window.tag({ tag = "-" .. FLOATED_TAG, window = window }))
      hl.dispatch(hl.dsp.window.float({ action = "off", window = window }))

      -- A split is shared evenly unless it was dragged, and then the window
      -- gets its share back. Dwindle counts a split from 0.1 to 1.9, with 1
      -- even and the first of the pair, the left or upper one, taking half
      -- of it. Asking a tiled window for a size outright is no use here:
      -- Hyprland takes that as an amount to grow by.
      if share then
        local ratio = (side == "l" or side == "u") and share * 2 or (1 - share) * 2
        if math.abs(ratio - 1) > 0.04 then
          hl.dispatch(hl.dsp.focus({ window = window }))
          hl.dispatch(hl.dsp.layout(string.format("splitratio %.3f exact", math.max(0.1, math.min(1.9, ratio)))))
        end
      end
    end

    hl.dispatch(hl.dsp.focus({ window = window }))
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
  end)
end

function o.docked_focus(address)
  local window = "address:" .. address

  quietly(function()
    hl.dispatch(hl.dsp.focus({ window = window }))
    hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = window }))
  end)
end
