-- The "docked" workspace mode: Omarchy's tiling (dwindle) layout, with the
-- titlebar buttons and the dock Omarchy otherwise keeps for floating workspaces.
--
-- Omarchy's o.workspace_mode knows dwindle, scrolling, and floating. This wraps
-- it: a docked workspace is handed on as dwindle, and remembered here so its
-- windows get titlebars. The mode is saved in the same per-workspace files
-- Omarchy writes (~/.local/state/omarchy/workspace-layouts), which is where the
-- dock (~/.config/omarchy/plugins/kira.docked) and the scripts read it from:
--   ~/.local/bin/docked-layout-cycle     cycles the modes, docked included
--   ~/.local/bin/docked-window-minimize  minimizes on docked workspaces too
--
-- Has to load before default.hypr.toggles, which runs the saved modes.

local workspace_modes = require("default.hypr.workspace-modes")
local paths = require("default.hypr.paths")

-- Windows on floating and docked workspaces carry this tag, and the titlebar
-- plugin draws on the windows that have it. Omarchy scopes the plugin with its
-- workspace_tag option instead, but that also leaves out every tiled window, so
-- the option is cleared and a window rule does the scoping (see refresh_titlebars).
local TITLEBAR_TAG = "docked-titlebar"
local TITLEBARS = "/usr/lib/omarchy-hyprland-titlebars/titlebars.so"
local MINIMIZE = paths.home .. "/.local/bin/docked-window-minimize"

-- Omarchy's own are 30 and 20. A button's glyph is drawn at 0.62 of its size,
-- and a button has to fit inside the bar.
local BAR_HEIGHT = 32
local BUTTON_SIZE = 26
-- Whether a titlebar names its app. The plugin can only write the name, not
-- draw the app's icon.
local SHOW_TITLE = false

-- Apps that draw window buttons of their own, as Lua patterns matched against
-- the window class (find one with: hyprctl clients). They get no titlebar, so
-- the buttons are not there twice; Super + M still minimizes them.
local OWN_CONTROLS = {
  "^org%.telegram%.desktop",
}

local function own_controls(class)
  for _, pattern in ipairs(OWN_CONTROLS) do
    if (class or ""):find(pattern) then
      return true
    end
  end

  return false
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

local function has_titlebars(id)
  local mode = modes[tostring(id)] or default_mode
  return mode == "docked" or mode == "floating"
end

local function anything_docked()
  if default_mode == "docked" then
    return true
  end

  for _, mode in pairs(modes) do
    if mode == "docked" then
      return true
    end
  end

  return false
end

-- Special and named workspaces report an id below 1, and a window there keeps
-- what it arrived with, as it does for Omarchy's floating mode. The workspace
-- is passed in when a window is still on its way to it.
local function sync(window, workspace)
  local id = tonumber(workspace and workspace.id or (window.workspace and window.workspace.id))
  if not id or id < 1 then
    return
  end

  local titled = has_titlebars(id) and not own_controls(window.class)
  hl.dispatch(hl.dsp.window.tag({ tag = (titled and "+" or "-") .. TITLEBAR_TAG, window = window }))
end

local function sync_all(windows)
  for _, window in ipairs(windows) do
    sync(window)
  end
end

-- Omarchy's minimize button only works on floating workspaces, and the plugin
-- cannot take a button back, so the button is pointed at the script that
-- minimizes on docked ones too as it is added, and given this file's size.
-- Omarchy and this file both add the buttons, whichever sets the titlebars up
-- first, so a repeat is dropped.
local added = {}

local function hook_buttons()
  local bars = hl.plugin.hyprbars
  if not bars then
    return false
  end

  bars.raw_add_button = bars.raw_add_button or bars.add_button
  bars.add_button = function(button)
    if added[button.icon] then
      return
    end
    added[button.icon] = true
    button.size = BUTTON_SIZE

    if button.action:find("^omarchy%-hyprland%-window%-minimize ") then
      button.action = MINIMIZE .. " %WINDOW%"
    end

    return bars.raw_add_button(button)
  end

  return true
end

local function theme_colors()
  local colors = {}
  local file = io.open(paths.home .. "/.local/state/omarchy/current/theme/colors.toml", "r")

  if file then
    for line in file:lines() do
      local key, value = line:match('^%s*([%w_]+)%s*=%s*"#(%x%x%x%x%x%x)"')
      if key then
        colors[key] = "rgb(" .. value .. ")"
      end
    end

    file:close()
  end

  local background = colors.background or "rgb(1a1b26)"
  local titlebar = colors.lighter_background
  if not titlebar or titlebar == background then
    titlebar = colors.selection or background
  end

  return { foreground = colors.foreground or "rgb(c0caf5)", titlebar = titlebar }
end

-- Omarchy sets the titlebars up itself once a workspace floats. With docked
-- workspaces and nothing floating that never happens, so this does the same
-- setup, kept in step with titlebars() in default/hypr/workspace-modes.lua.
local configured = false

local function set_up_titlebars()
  if configured then
    return
  end

  local file = io.open(TITLEBARS, "r")
  if not file then
    return
  end
  file:close()

  hl.plugin.load(TITLEBARS)

  -- On the first load of a session the plugin reloads the config once it is
  -- in, and that pass finds it here.
  if not hook_buttons() then
    return
  end
  configured = true

  local colors = theme_colors()
  local window = [[window = "address:%WINDOW%"]]
  local maximize = "hyprctl dispatch 'hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", " .. window .. " })'"

  hl.config({
    plugin = {
      hyprbars = {
        enabled = true,
        bar_height = BAR_HEIGHT,
        bar_color = colors.titlebar,
        col = { text = colors.foreground },
        bar_text_font = "monospace",
        bar_text_size = 12,
        bar_text_weight = "normal",
        bar_text_align = "left",
        bar_buttons_alignment = "right",
        bar_part_of_window = true,
        bar_precedence_over_border = true,
        bar_padding = 10,
        bar_button_padding = 8,
        button_rounding = 0,
        icon_on_hover = false,
        inactive_button_color = colors.titlebar,
        on_double_click = maximize,
      },
    },
  })

  for _, button in ipairs({
    { icon = "×", action = "hyprctl dispatch 'hl.dsp.window.close({ " .. window .. " })'" },
    { icon = "□", action = maximize },
    { icon = "−", action = MINIMIZE .. " %WINDOW%" },
  }) do
    hl.plugin.hyprbars.add_button({
      bg_color = colors.titlebar,
      fg_color = colors.foreground,
      size = BUTTON_SIZE,
      icon = button.icon,
      action = button.action,
    })
  end
end

-- The dock draws a titlebar on the picture it folds a minimized window into,
-- and reads how one looks from here, so the two cannot drift apart.
local function publish_titlebar()
  local colors = theme_colors()
  local function hex(color)
    return "#" .. (color:match("%x%x%x%x%x%x") or "000000")
  end

  local dir = paths.state_home .. "/docked-mode"
  os.execute("mkdir -p '" .. dir:gsub("'", "'\\''") .. "'")
  local file = io.open(dir .. "/titlebar.json", "w")
  if not file then
    return
  end

  file:write(string.format(
    '{"height":%d,"button":%d,"padding":10,"buttonPadding":8,"color":"%s","text":"%s","icons":["×","□","−"]}\n',
    BAR_HEIGHT, BUTTON_SIZE, hex(colors.titlebar), hex(colors.foreground)
  ))
  file:close()
end

-- Run after anything of Omarchy's that may have set the titlebars up, which
-- points the plugin back at its floating tag and its own look each time.
-- The rule needs the plugin loaded, as the effect it sets is the plugin's.
-- Without it a plugin with no workspace_tag draws on every window, so the two
-- are only ever set together.
--
-- It is one rule, matching on the tag alone, on purpose. Hyprland keeps one
-- value per plugin effect and, when a window changes, runs only the rules that
-- match on what changed. A catch-all rule turning titlebars off beside a tag
-- rule turning them on would win whenever a window's class was looked at again.
local scoped = false

local function refresh_titlebars()
  if anything_docked() then
    set_up_titlebars()
  end

  if not hl.plugin.hyprbars then
    return
  end

  if not scoped then
    scoped = true
    hl.window_rule({ name = "docked-titlebar", match = { tag = "negative:" .. TITLEBAR_TAG }, ["hyprbars:no_bar"] = true })
  end

  hl.config({ plugin = { hyprbars = { workspace_tag = "", bar_height = BAR_HEIGHT, bar_title_enabled = SHOW_TITLE } } })
end

hook_buttons()

local workspace_mode = o.workspace_mode

function o.workspace_mode(spec)
  if spec.default then
    default_mode = spec.default
    workspace_mode({ default = tiled(spec.default) })
    refresh_titlebars()
    return
  end

  local workspace = tostring(spec.workspace)
  modes[workspace] = spec.mode

  workspace_mode({ workspace = spec.workspace, mode = tiled(spec.mode) })
  refresh_titlebars()
  sync_all(hl.get_workspace_windows(workspace))
end

-- Runs once every saved mode has loaded, and brings the open windows in line
-- with the modes as they now stand.
local apply = workspace_modes.apply

function workspace_modes.apply()
  apply()
  refresh_titlebars()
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
        if not across and has_titlebars(id) then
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
