import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.services as Services
import "DockModel.js" as DockModel

// An app dock: pinned apps, running apps, and a grid of every app. A floating
// workspace has no tiles to hand the apps out, so the dock is a place to find
// them there. Tiled workspaces get it too, unless turned off. It stays out
// on an empty workspace and hides once there is a window, and it is where
// minimized windows wait.
//
// This is Omarchy's dock with the docked workspace layout added (see
// ~/.config/hypr/docked.lua): on a docked workspace it stays out and keeps its
// strip of the screen to itself, windows fold into it and unfold back out, and
// its icons swell under the pointer and say what their windows are doing.
Item {
  id: root

  property var shell: null
  property var manifest: null

  // The shell hands its app library to its own plugins and to menus, which a
  // clone of the dock is neither, so the dock keeps a library of its own: the
  // same component, listing and launching apps the way the shell's does.
  readonly property var appLibrary: shell && shell.appLibrary ? shell.appLibrary : ownAppLibrary

  Services.AppLibrary { id: ownAppLibrary }
  // The shell hands its settings to its own plugins only, and this is a clone,
  // so the dock reads its part of shell.json itself: the user's, which
  // omarchy-dock writes, and the defaults it falls back on.
  property var dockConfig: ({})
  property var defaultDockConfig: ({})

  function dockSection(text) {
    try {
      var config = JSON.parse(text || "{}")
      return config && config.dock && typeof config.dock === "object" ? config.dock : ({})
    } catch (error) {
      return ({})
    }
  }

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.dockConfig = root.dockSection(text())
    onLoadFailed: root.dockConfig = ({})
  }

  // How a titlebar looks, which docked.lua writes out as it sets them up.
  property var titlebarLook: null

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/docked-mode/titlebar.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.titlebarLook = JSON.parse(text() || "null") } catch (error) { root.titlebarLook = null }
    }
    onLoadFailed: root.titlebarLook = null
  }

  // A window's titlebar is this tall, or not there at all.
  function barHeight(titled) {
    return titled && root.titlebarLook ? Math.max(0, Number(root.titlebarLook.height) || 0) : 0
  }

  FileView {
    path: (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/config/omarchy/shell.json"
    printErrors: false
    onLoaded: root.defaultDockConfig = root.dockSection(text())
  }
  readonly property string position: DockModel.normalizePosition(dockConfig.position)
  readonly property bool vertical: DockModel.isVertical(position)
  readonly property string visibility: DockModel.normalizeVisibility(dockConfig.visibility, dockConfig.autohide)
  // Auto unless set to glassy or none, or turned on or off as the
  // backdrop it used to be.
  readonly property string background: dockConfig.background || (dockConfig.backdrop === false ? "none" : dockConfig.backdrop === true ? "glassy" : "auto")
  // Hyprland blurs behind the dock only while its toggle follows a dock that is
  // turned on and may show its shelf, so whatever wrote shell.json, the shell
  // brings it along, from its first start onwards.
  readonly property bool blurred: background !== "none" && visibility !== "off"
  onBlurredChanged: Util.execDetached("omarchy-dock sync-glass")

  // A dock being dragged by its apps button: the screen it is on, the edge it
  // would land on, and its size, for the outline that previews the move.
  property var moveScreen: null
  property string moveEdge: ""
  property real moveLength: 0
  property real moveThickness: 0

  // The dock's order for the session, as desktop ids, set when the user moves
  // an app: a drag moves it, and keeping it in the dock puts it at the end. An
  // app the order does not know yet goes at the end. Pins are saved in this
  // order.
  property var order: []

  // A reorder shows at once rather than when the saved config comes back.
  // Pins saved from outside the dock in another order, such as a reset to the
  // defaults, take over from the session's order.
  property var pendingPins: null
  onDockConfigChanged: {
    if (!pendingPins && !DockModel.orderKeepsPins(order, DockModel.pinnedIds(dockConfig, defaultDockConfig))) order = []
    pendingPins = null
  }

  // Entries that can claim a terminal app's window: those run in a terminal,
  // and those that hand the terminal an app id of their own.
  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  // Entries that name a web app's window, which can claim that app's other
  // windows.
  readonly property var webAppEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (String(entry.startupClass || "").indexOf("chrome-") === 0)
        out.push({ id: entry.id, startupClass: entry.startupClass })
    }
    return out
  }

  // The windows asking for attention, by address, from when Hyprland says one
  // is until it has been focused or has closed.
  property var urgentWindows: ({})

  function setUrgent(address, urgent) {
    var key = String(address || "").replace(/^0x/, "")
    if (!key || (root.urgentWindows[key] === true) === urgent) return
    var next = Object.assign({}, root.urgentWindows)
    if (urgent) next[key] = true
    else delete next[key]
    root.urgentWindows = next
  }

  function entryForAppId(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = DockModel.claimingEntryId(appId, root.terminalEntries) || DockModel.webAppEntryId(appId, root.webAppEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  // A pinned app that is not installed has nothing to launch, so it is left
  // out until it is. Windows are matched to the desktop entry that claims them.
  readonly property var items: {
    var appsRevision = DesktopEntries.applications.values.length
    var pinned = (root.pendingPins || DockModel.pinnedIds(dockConfig, defaultDockConfig)).filter(function(id) {
      return !!DesktopEntries.byId(id)
    })

    var windows = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i].wayland
      if (!toplevel || !toplevel.appId) continue
      var workspace = toplevels[i].workspace
      var minimized = !!workspace && DockModel.isMinimizedWorkspace(workspace.name)
      // A dialog belongs to its parent's window and has no place of its own,
      // unless it is minimized: the dock is then the only way back to it.
      if (toplevel.parent && !minimized) continue
      var entry = root.entryForAppId(toplevel.appId)
      windows.push({
        key: entry ? DockModel.standInKey(entry.id, entry.categories, pinned) : toplevel.appId,
        hasEntry: !!entry && !entry.noDisplay,
        workspaceId: workspace ? workspace.id : -1,
        minimized: minimized,
        // A window asking for attention may not take focus (see
        // misc.focus_on_activate), so its dock icon says so instead.
        urgent: root.urgentWindows[String(toplevels[i].address || "").replace(/^0x/, "")] === true,
        address: toplevels[i].address,
        toplevel: toplevel
      })
    }

    return DockModel.orderItems(DockModel.buildItems(pinned, windows), root.order)
  }

  readonly property var itemsByKey: {
    var byKey = {}
    for (var i = 0; i < root.items.length; i++) byKey[root.items[i].key] = root.items[i]
    return byKey
  }

  function itemFor(key) {
    return root.itemsByKey[key] || null
  }

  // The dock's slots follow this model rather than the items list itself, so
  // a slot survives a window opening or closing instead of being rebuilt
  // under the pointer, and a reorder moves slots rather than replacing them.
  property alias itemModel: itemModel

  ListModel { id: itemModel }

  onItemsChanged: syncItemModel()

  function shownKeys() {
    return root.items.map(function(item) { return item.key })
  }

  function syncItemModel() {
    var keys = root.items.map(function(item) { return item.key })
    for (var i = 0; i < keys.length; i++) {
      if (i < itemModel.count && itemModel.get(i).key === keys[i]) continue
      var found = -1
      for (var j = i + 1; j < itemModel.count; j++) {
        if (itemModel.get(j).key === keys[i]) { found = j; break }
      }
      if (found >= 0) itemModel.move(found, i, 1)
      else itemModel.insert(i, { key: keys[i] })
    }
    if (itemModel.count > keys.length) itemModel.remove(keys.length, itemModel.count - keys.length)
    root.settleLaunches()
  }

  // An app launched from the dock pulses its dot until a new window of it
  // shows up, a bar panel opens, or ten seconds pass.
  property var launches: ({})
  readonly property int launchTimeout: 10000

  function isLaunching(key) {
    return root.launches[key] !== undefined
  }

  function settleLaunches() {
    var next = {}
    var changed = false
    var now = Date.now()
    for (var key in root.launches) {
      var launch = root.launches[key]
      var item = root.itemsByKey[key]
      var windows = item ? item.windows.length : 0
      if (windows > launch.windows || now - launch.at > root.launchTimeout) changed = true
      else next[key] = launch
    }
    if (changed) root.launches = next
  }

  Timer {
    interval: 1000
    repeat: true
    running: Object.keys(root.launches).length > 0
    onTriggered: root.settleLaunches()
  }

  Connections {
    target: root.shell ? root.shell.bar : null
    ignoreUnknownSignals: true
    function onActivePopoutChanged() {
      if (root.shell.bar.activePopout && Object.keys(root.launches).length > 0) root.launches = ({})
    }
  }

  function entryFor(item) {
    return item ? DesktopEntries.byId(item.key) : null
  }

  function nameFor(item) {
    var entry = entryFor(item)
    return entry && entry.name ? String(entry.name) : (item ? String(item.key) : "")
  }

  function iconFor(item) {
    var entry = entryFor(item)
    return root.iconSource(DockModel.iconCandidates(entry ? entry.icon : "", item ? item.key : ""))
  }

  // An icon for the first of the names that has one. The library looks a name
  // up in its own index first, which keeps the first file found for it. For
  // an app that ships only PNGs, such as VMware, that is its smallest, 16
  // pixels, and it blurs at dock size. A small PNG is passed over for the
  // icon theme's lookup, which picks the size asked for.
  function iconSource(icon) {
    var candidates = Array.isArray(icon) ? icon : [icon]
    var source = ""
    if (root.appLibrary) {
      source = root.appLibrary.iconSource(candidates)
    } else {
      for (var i = 0; i < candidates.length && !source; i++) source = Quickshell.iconPath(String(candidates[i] || ""), true)
      if (!source) source = Quickshell.iconPath("application-x-executable", true)
    }
    var size = /\/(\d+)x\d+\/[^\/]+\/[^\/?]+\.png(\?.*)?$/.exec(String(source))
    if (size && Number(size[1]) < 64) {
      for (var j = 0; j < candidates.length; j++) {
        var themed = Quickshell.iconPath(String(candidates[j] || ""), true)
        if (themed.length > 0) return themed
      }
    }
    return source
  }

  function launch(item) {
    var entry = entryFor(item)
    if (!entry) return
    var next = Object.assign({}, root.launches)
    next[item.key] = { at: Date.now(), windows: item.windows.length }
    root.launches = next
    root.launchEntry(entry)
  }

  function launchEntry(entry) {
    if (entry && root.appLibrary) root.appLibrary.launch(entry.id, entry.name)
  }

  function activate(item) {
    if (!item) return
    var monitor = Hyprland.focusedMonitor
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    var mode = root.appLibrary ? root.appLibrary.dockClickMode(item.key) : ""
    var index = DockModel.pickClickWindow(mode, item.windows.map(function(window) {
      return { workspaceId: window.workspaceId, minimized: window.minimized, activated: window.toplevel.activated }
    }), workspaceId)
    if (index < 0) {
      root.launch(item)
      return
    }
    root.bringForward(item.windows[index])
  }

  property var pendingNoAnimUnsets: []

  function scheduleNoAnimUnset(address) {
    if (pendingNoAnimUnsets.indexOf(address) < 0)
      pendingNoAnimUnsets = pendingNoAnimUnsets.concat([address])
    noAnimUnsetTimer.restart()
  }

  function flushNoAnimUnsets() {
    noAnimUnsetTimer.stop()
    var addresses = pendingNoAnimUnsets
    pendingNoAnimUnsets = []
    for (var i = 0; i < addresses.length; i++)
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", window = \"address:" + addresses[i] + "\" })")
  }

  // If the dock is disabled or reloaded within 400ms of restoring a minimized
  // window, flush pending resets immediately so no_anim isn't left stuck on.
  Component.onDestruction: flushNoAnimUnsets()

  Timer {
    id: noAnimUnsetTimer
    interval: 400
    repeat: false
    onTriggered: root.flushNoAnimUnsets()
  }

  // Runs Hyprland dispatchers with the pointer left where it is. Hyprland
  // moves the pointer to the middle of a window it focuses or carries to
  // another workspace, which suits the keyboard; a click on the dock should
  // leave the pointer on the dock. The setting that stops it is put back as it
  // was straight after, in the same call, so nothing else sees it changed.
  function quietCommand(steps) {
    var chunk = "local warps = hl.get_config(\"cursor.no_warps\") == true "
      + "hl.config({ cursor = { no_warps = true } }) "
      + "pcall(function() "
      + steps.map(function(step) { return "hl.dispatch(" + step + ") " }).join("")
      + "end) "
      + "hl.config({ cursor = { no_warps = warps } })"
    return "hyprctl eval " + Util.shellQuote(chunk) + " >/dev/null"
  }

  // Asks docked.lua, which keeps what the dock and the scripts ask of Hyprland
  // in one place, and falls back on the dispatchers when it is not loaded.
  function askCommand(call, steps) {
    return "{ hyprctl eval " + Util.shellQuote(call) + " >/dev/null 2>&1 || " + root.quietCommand(steps) + "; }"
  }

  // Focuses a window and raises it.
  function focusCommand(address) {
    var target = "window = \"address:" + address + "\""
    return root.askCommand("o.docked_focus(\"" + address + "\")", [
      "hl.dsp.focus({ " + target + " })",
      "hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })"
    ])
  }

  // Carries a window to a workspace, focused and on top.
  function carryCommand(address, workspace) {
    var target = "window = \"address:" + address + "\""
    return root.askCommand("o.docked_restore(\"" + address + "\", " + workspace + ")", [
      "hl.dsp.window.move({ workspace = \"" + workspace + "\", " + target + " })",
      "hl.dsp.focus({ " + target + " })",
      "hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })"
    ])
  }

  function dispatchCommand(step) {
    return "hyprctl dispatch " + Util.shellQuote(step) + " >/dev/null"
  }

  // Brings a minimized window back to a workspace, simply there again.
  function restoreCommand(address, workspace) {
    var target = "window = \"address:" + address + "\""
    return root.dispatchCommand("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", " + target + " })")
      + " && " + root.carryCommand(address, workspace)
      + "; sleep 0.4; " + root.dispatchCommand("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", " + target + " })")
  }

  // The dock item a window belongs to, by the window's address.
  function keyFor(address) {
    var wanted = String(address || "").replace(/^0x/, "")
    for (var i = 0; i < root.items.length; i++) {
      var windows = root.items[i].windows
      for (var j = 0; j < windows.length; j++) {
        if (String(windows[j].address || "").replace(/^0x/, "") === wanted) return root.items[i].key
      }
    }
    return ""
  }

  function screenOf(monitor) {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) {
      if (Hyprland.monitorFor(screens[i]) === monitor) return screens[i]
    }
    return null
  }

  // A window the dock brings forward lands on top of the others, focused; a
  // minimized one first comes back to the workspace in front of the user,
  // unfolding out of its icon when there is a picture of it to unfold.
  function bringForward(window) {
    var address = String(window.address || "").trim()
    if (address && address.indexOf("0x") !== 0) address = "0x" + address
    if (!/^0x[0-9a-f]+$/i.test(address)) {
      window.toplevel.activate()
      return
    }
    if (!window.minimized) {
      Util.execDetached(root.focusCommand(address))
      return
    }
    var monitor = Hyprland.focusedMonitor
    var workspace = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    if (!(workspace >= 1)) return
    if (root.unfold(window, address, workspace, monitor)) return
    Util.execDetached(root.restoreCommand(address, workspace))
  }

  // The window being unfolded: its address, the workspace it is coming back
  // to, and where that workspace's monitor sits.
  property var restoring: null

  // Starts unfolding a minimized window out of its dock icon. False when there
  // is nothing to play it with, which leaves the caller to bring it back.
  function unfold(window, address, workspace, monitor) {
    if (Style.reduceMotion || minimizeEffect.busy || restoreProc.running || !window.toplevel) return false
    var screen = root.screenOf(monitor)
    var dockWindow = screen ? root.dockOn(screen) : null
    if (!dockWindow) return false
    if (!minimizeEffect.restore(screen, window.toplevel, dockWindow.slotCenter(root.keyFor(address)), dockWindow.vertical)) return false
    root.restoring = { address: address, workspace: workspace, x: monitor.x, y: monitor.y }
    return true
  }

  // Brings the window in unseen and reports its box, after a moment for the
  // app to draw itself at its new size: docked.lua hides windows carrying the
  // tag. The tag comes off again whatever becomes of the effect.
  function bringInUnseenCommand(address, workspace) {
    var target = "window = \"address:" + address + "\""
    var show = root.dispatchCommand("hl.dsp.window.tag({ tag = \"-docked-restoring\", " + target + " })")
      + "; " + root.dispatchCommand("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", " + target + " })")
    return root.dispatchCommand("hl.dsp.window.tag({ tag = \"+docked-restoring\", " + target + " })")
      + "; ( sleep 2.5; " + show + " ) >/dev/null 2>&1 & "
      + root.dispatchCommand("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", " + target + " })")
      + " && " + root.carryCommand(address, workspace)
      + "; sleep 0.08; hyprctl clients -j | jq -r --arg address " + Util.shellQuote(address)
      + " 'first(.[] | select(.address == $address)) | [.at[0], .at[1], .size[0], .size[1], (if ((.tags // []) | index(\"docked-titlebar\")) then 1 else 0 end)] | join(\" \")'"
  }

  function showCommand(address) {
    var target = "window = \"address:" + address + "\""
    return root.dispatchCommand("hl.dsp.window.tag({ tag = \"-docked-restoring\", " + target + " })")
      + "; sleep 0.3; " + root.dispatchCommand("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", " + target + " })")
  }

  Process {
    id: restoreProc
    stdout: StdioCollector {
      onStreamFinished: {
        var box = text.trim().split(/\s+/).map(Number)
        var from = root.restoring
        var known = from && box.length === 5 && box.every(function(n) { return isFinite(n) })
        var bar = known ? root.barHeight(box[4] === 1) : 0
        minimizeEffect.unfoldTo(known ? Qt.rect(box[0] - from.x, box[1] - from.y - bar, box[2], box[3] + bar) : Qt.rect(0, 0, 0, 0), bar)
      }
    }
  }

  function quit(item) {
    if (!item) return
    var windows = item.windows.slice()
    for (var i = 0; i < windows.length; i++) windows[i].toplevel.close()
  }

  function openApps() {
    appGrid.open()
  }

  readonly property var pinnedKeys: root.pendingPins || DockModel.pinnedIds(root.dockConfig, root.defaultDockConfig)

  function isPinned(key) {
    return root.pinnedKeys.indexOf(key) >= 0
  }

  // Moves an app to a slot in the dock's order, pinning it there; the pins are
  // saved in the new order. The index counts the slots once the app has left
  // its own.
  function placeAt(key, index) {
    if (!key) return
    root.order = DockModel.orderWithKeyAt(root.shownKeys(), key, index)
    var pinned = {}
    root.pinnedKeys.forEach(function(other) { pinned[other] = true })
    pinned[key] = true
    root.savePins(DockModel.pinsInOrder(root.order, pinned, root.pinnedKeys))
  }

  // A reorder shows at once; the saved config catches up after.
  function savePins(pins) {
    root.pendingPins = pins
    Util.execDetached("omarchy-dock pinned " + pins.map(function(id) { return Util.shellQuote(id) }).join(" "))
  }

  function moveItem(fromIndex, toIndex) {
    if (fromIndex !== toIndex) root.placeAt(root.shownKeys()[fromIndex], toIndex)
  }

  // An app dropped before the slot at index, counted as the slots stand.
  function pinAt(key, index) {
    var from = root.shownKeys().indexOf(key)
    root.placeAt(key, from >= 0 && from < index ? index - 1 : index)
  }

  // Keeping an app in the dock puts it at the end; taking one out leaves it in
  // its slot while it still runs.
  function setPinned(key, pinned) {
    if (!key) return
    if (pinned) {
      root.placeAt(key, root.shownKeys().length)
    } else {
      root.pendingPins = root.pinnedKeys.filter(function(other) { return other !== key })
      Util.execDetached("omarchy-dock unpin " + Util.shellQuote(key))
    }
  }

  // Each workspace's layout is read once and cached. It only changes through
  // the layout commands, which ask the dock to refresh, or a config reload.
  // A refresh reads every layout again but keeps the old ones until the new
  // ones arrive: a theme switch reloads the config, and clearing them would
  // hide the dock in the middle of the switch.
  property var modes: ({})
  property var readModes: ({})
  property var pendingModes: []
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  function isFloating(workspaceId) {
    return root.modes[workspaceId] === "floating"
  }

  // A docked workspace tiles its windows and keeps the dock out.
  function isDocked(workspaceId) {
    return root.modes[workspaceId] === "docked"
  }

  function readMode(workspaceId) {
    if (!(workspaceId >= 1) || root.readModes[workspaceId]) return
    root.readModes[workspaceId] = true
    root.pendingModes.push(workspaceId)
    root.readNextMode()
  }

  function readNextMode() {
    if (modeProc.running || root.pendingModes.length === 0) return
    root.modeProcWorkspace = root.pendingModes.shift()
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["omarchy-hyprland-workspace-layout-current", String(root.modeProcWorkspace)]
    modeProc.running = true
  }

  function refresh() {
    root.readModes = ({})
    root.pendingModes = []
    root.modeGeneration++
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      if (monitors[i].activeWorkspace) root.readMode(monitors[i].activeWorkspace.id)
    }
    // Read the rest ahead of time, so the dock shows or hides the moment the
    // user switches to one.
    var workspaces = Hyprland.workspaces.values
    for (var j = 0; j < workspaces.length; j++) root.readMode(workspaces[j].id)
  }

  Component.onCompleted: {
    refresh()
    syncItemModel()
    Util.execDetached("omarchy-dock sync-glass")
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        // A read that started before a refresh may predate the change.
        if (root.modeProcGeneration !== root.modeGeneration) return
        // A failed read is tried again the next time it is asked for.
        if (!mode) {
          delete root.readModes[root.modeProcWorkspace]
          return
        }
        var next = Object.assign({}, root.modes)
        next[root.modeProcWorkspace] = mode
        root.modes = next
      }
    }
    // Deferred: the process still reports running while it signals exit.
    onExited: Qt.callLater(root.readNextMode)
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") root.refresh()
      // Hyprland's list of monitors catches up a moment after it says one
      // came or went, so each dock asks which is its own again then.
      else if (name.indexOf("monitor") === 0) monitorSettle.restart()
      else if (name === "urgent") root.setUrgent(event.data, true)
      else if (name === "activewindowv2" || name === "closewindow") root.setUrgent(event.data, false)
      // Hyprland's window and workspace lists do not follow fullscreen on
      // their own.
      else if (name === "fullscreen") {
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
      }
    }
  }

  // Counted up when Hyprland's monitors change, for the docks to ask again
  // which monitor each of them is on.
  property int monitorRevision: 0

  Timer {
    id: monitorSettle
    interval: 600
    onTriggered: {
      root.monitorRevision++
      root.refresh()
    }
  }

  ShellIpc {
    target: "omarchy.dock"

    // The layout commands call this after changing a workspace's mode.
    function refresh(): void { root.refresh() }
    function apps(): void { appGrid.toggle() }
    // docked-window-minimize hands a window over to be played out into the
    // dock, and tucks it away itself unless this answers "ok".
    // What the dock makes of things, for when it is not where it should be:
    //   omarchy-shell omarchy.dock state
    function state(): string {
      return JSON.stringify({
        modes: root.modes,
        pending: root.pendingModes,
        reading: modeProc.running,
        docks: docks.instances.map(function(dock) {
          return {
            screen: dock.screen ? dock.screen.name : null,
            monitor: dock.monitor ? dock.monitor.name : null,
            workspace: dock.workspaceId,
            docked: dock.docked,
            shown: dock.shown,
            autohide: dock.autohide,
            fullscreen: dock.fullscreenMode,
            strip: dock.exclusiveZone
          }
        })
      })
    }
    // Brings a window back from the dock, as a click on its icon does.
    function restore(address: string): void {
      var wanted = String(address || "").replace(/^0x/, "")
      for (var i = 0; i < root.items.length; i++) {
        var windows = root.items[i].windows
        for (var j = 0; j < windows.length; j++) {
          if (String(windows[j].address || "").replace(/^0x/, "") === wanted) {
            root.bringForward(windows[j])
            return
          }
        }
      }
    }
    function minimize(address: string, workspace: int, x: int, y: int, width: int, height: int, titled: int): string {
      return root.minimize(address, workspace, x, y, width, height, titled === 1) ? "ok" : ""
    }
  }

  // Plays a window out into its dock icon and tucks it away once the effect
  // has a picture of it up. The box is the window's, in Hyprland's layout,
  // and titled says whether it has a titlebar over that.
  // False when there is nothing to play it with, which leaves it to the caller.
  function minimize(address, workspace, x, y, width, height, titled) {
    if (Style.reduceMotion || minimizeEffect.busy) return false

    var wanted = String(address || "").replace(/^0x/, "")
    var toplevel = null
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      if (String(toplevels[i].address || "").replace(/^0x/, "") === wanted) toplevel = toplevels[i]
    }
    if (!wanted || !toplevel || !toplevel.wayland || !toplevel.monitor) return false

    var screen = root.screenOf(toplevel.monitor)
    var dockWindow = screen ? root.dockOn(screen) : null
    if (!dockWindow) return false

    var key = root.keyFor(wanted)

    var target = "window = \"address:0x" + wanted + "\""
    // The picture is what leaves; the window under it is simply gone. Focus
    // goes back to the workspace, or it would stay with the hidden window.
    minimizeEffect.tuckAway = root.dispatchCommand("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", " + target + " })")
      + " ; " + root.askCommand("o.docked_minimize(\"0x" + wanted + "\", " + workspace + ")", [
        "hl.dsp.window.move({ workspace = \"special:minimized\", follow = false, " + target + " })",
        "hl.dsp.focus({ workspace = \"" + workspace + "\" })"
      ])
      + " ; sleep 0.4 ; " + root.dispatchCommand("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", " + target + " })")

    var bar = root.barHeight(titled)
    var from = Qt.rect(x - toplevel.monitor.x, y - toplevel.monitor.y - bar, width, height + bar)
    return minimizeEffect.play(screen, toplevel.wayland, from, dockWindow.slotCenter(key), dockWindow.vertical, bar)
  }

  MinimizeEffect {
    id: minimizeEffect

    property string tuckAway: ""

    titlebar: root.titlebarLook

    onCaptured: Util.execDetached(tuckAway)
    onReady: {
      if (!root.restoring) return
      restoreProc.command = ["bash", "-c", root.bringInUnseenCommand(root.restoring.address, root.restoring.workspace)]
      restoreProc.running = true
    }
    onLanded: if (root.restoring) Util.execDetached(root.showCommand(root.restoring.address))
  }

  // An app dragged out of the app grid: the grid holds the pointer and
  // reports where it is, and the dock on that screen shows where it would land.
  function dockOn(screen) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) return windows[i]
    }
    return null
  }

  function moveExternalDrag(screen, x, y) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) windows[i].moveExternalDrag(x, y)
      else windows[i].endExternalDrag()
    }
  }

  function dropExternalDrag(screen, x, y, key) {
    var target = root.dockOn(screen)
    if (target) target.dropExternalDrag(x, y, key)
    root.endExternalDrag()
  }

  function endExternalDrag() {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) windows[i].endExternalDrag()
  }

  Variants {
    id: docks
    model: Quickshell.screens

    delegate: Component {
      DockWindow {
        required property var modelData

        screen: modelData
        dock: root
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DockMovePreview {
        required property var modelData

        screen: modelData
        showOn: modelData
        dock: root
      }
    }
  }

  AppGrid {
    id: appGrid
    appLibrary: root.appLibrary
    dock: root
  }
}
