import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Plays a minimized window out into the dock, and back out of it when it is
// restored: its sides pinch into a funnel pointing at its dock icon, and the
// window pours down it, or back up.
//
// Hyprland can only slide, pop, or fade a window, so the window itself is not
// what moves. One frame of it is captured, and that picture is what gets bent,
// while the real window is tucked away or brought in underneath it. Cut into
// strips, each one is placed and squeezed on its own, which is enough rows to
// read as a curve.
//
// The sums are done for a dock below or above the window. For one at the side
// they are the same sums with x and y changed over, so everything here is
// reckoned along the way the window flows and across it, and only turned into
// x and y where something is put on screen.
PanelWindow {
  id: effect

  // The window's box, titlebar included, and its dock icon, both relative to
  // the screen.
  property rect from: parked
  // How a titlebar looks, as docked.lua publishes it, and how tall this
  // window's is: nothing for a window without one. A window's picture is of
  // what the app draws, which leaves the titlebar out, so one is drawn on.
  property var titlebar: null
  property real barHeight: 0
  property point to
  // 0 is the window in its box and 1 is all of it in the dock.
  property real progress: 0
  property bool busy: false
  // Folding a window away, or unfolding one back out.
  property bool unfolding: false
  // The picture is on the move. A window being unfolded is brought in first,
  // unseen, so the picture is of the window as it will be, at the size it
  // comes back to, and the picture waits for that.
  property bool flowing: false
  // The window being unfolded, until there is a box to take its picture at.
  property var pending: null
  // The picture fades away over the unfolded window as that fades in.
  property real settled: 1
  readonly property rect parked: Qt.rect(-4000, 0, 400, 300)

  // Folding: the picture is covering the window, which can go.
  signal captured()
  // Unfolding: bring the window in unseen and call unfoldTo with its box.
  signal ready()
  // Unfolding: the picture is lying over the window, which can be shown. Also
  // sent when no picture came, as the window is in by then and has to show.
  signal landed()

  // How long the window takes to pour into the dock or back out, in
  // milliseconds. The one number to change to speed the effect up or down.
  readonly property int duration: 330

  readonly property int strips: 48
  // The width the window is pinched to at the dock.
  readonly property real landWidth: Math.round(36 * Style.fontScale)
  // A dock at the side of the screen: the window flows along x.
  property bool sideways: false
  // The window's box and its dock icon, along the flow and across it.
  readonly property real boxStart: sideways ? from.x : from.y
  readonly property real boxLength: sideways ? from.width : from.height
  readonly property real boxSide: sideways ? from.y : from.x
  readonly property real boxBreadth: sideways ? from.height : from.width
  readonly property real dockAlong: sideways ? to.x : to.y
  readonly property real dockAcross: sideways ? to.y : to.x
  // A dock above or left of the window pulls it backwards along the flow.
  readonly property bool backward: dockAlong < boxStart + boxLength / 2
  // The edge that leaves last and the one that arrives first.
  readonly property real farEdge: backward ? boxStart + boxLength : boxStart
  readonly property real nearEdge: backward ? boxStart : boxStart + boxLength

  function play(onScreen, toplevel, fromBox, toPoint, dockAtSide, bar) {
    if (effect.busy || !toplevel || fromBox.width < 1 || fromBox.height < 1) return false
    effect.screen = onScreen
    effect.from = fromBox
    effect.to = toPoint
    effect.sideways = dockAtSide === true
    effect.barHeight = Math.max(0, Number(bar) || 0)
    effect.progress = 0
    effect.settled = 1
    effect.unfolding = false
    effect.flowing = true
    effect.busy = true
    capture.captureSource = toplevel
    giveUp.interval = 300
    giveUp.restart()
    return true
  }

  function restore(onScreen, toplevel, fromPoint, dockAtSide) {
    if (effect.busy || !toplevel) return false
    effect.screen = onScreen
    effect.from = effect.parked
    effect.to = fromPoint
    effect.sideways = dockAtSide === true
    effect.progress = 1
    effect.settled = 1
    effect.unfolding = true
    effect.flowing = false
    effect.pending = toplevel
    effect.busy = true
    giveUp.interval = 1500
    giveUp.restart()
    Qt.callLater(effect.ready)
    return true
  }

  // The box the restored window has come back to, titlebar included, and how
  // tall that is. Its picture is taken now.
  function unfoldTo(box, bar) {
    if (!effect.busy || !effect.unfolding || effect.flowing || !effect.pending) return
    effect.barHeight = Math.max(0, Number(bar) || 0)
    if (box.width < 1 || box.height < 1) {
      effect.landed()
      effect.finish()
      return
    }
    effect.from = box
    capture.captureSource = effect.pending
    effect.pending = null
    giveUp.interval = 400
    giveUp.restart()
  }

  function finish() {
    giveUp.stop()
    settle.stop()
    run.stop()
    settling.stop()
    effect.busy = false
    effect.flowing = false
    effect.pending = null
    capture.captureSource = null
    effect.from = effect.parked
  }

  function clamp(value) {
    return Math.max(0, Math.min(1, value))
  }

  function easeInOut(t) {
    return t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2
  }

  // The near edge reaches the dock first, the far edge follows it in, and the
  // funnel forms while the near edge travels.
  readonly property real nearSlide: easeInOut(clamp(progress / 0.55))
  readonly property real farSlide: Math.pow(clamp((progress - 0.2) / 0.8), 2)
  readonly property real pinch: easeInOut(clamp(progress / 0.45))
  readonly property real farNow: farEdge + (dockAlong - farEdge) * farSlide
  readonly property real nearNow: nearEdge + (dockAlong - nearEdge) * nearSlide
  readonly property real fade: 1 - clamp((progress - 0.85) / 0.15)

  // Where a row of the window sits along the flow, by how far it is from the
  // far edge.
  function rowAt(along) {
    return farNow + (nearNow - farNow) * along
  }

  // How far a row at this point of the flow is pinched towards the landing
  // width: not at all where the window started, fully at the dock, along an S
  // in between.
  function pinchAt(point) {
    var span = dockAlong - farEdge
    var along = span === 0 ? 1 : clamp((point - farEdge) / span)
    return (1 - Math.cos(Math.PI * along)) / 2 * pinch
  }

  visible: effect.busy
  color: "transparent"
  WlrLayershell.namespace: "omarchy-dock-minimize"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  // Nothing here takes the pointer.
  mask: Region {}

  // Until the strips take over, this is the picture: sitting over a window
  // about to fold, and out of sight, at the size of its box, for one about to
  // unfold.
  Item {
    id: picture

    x: effect.unfolding && !effect.flowing ? -effect.from.width - 100 : effect.from.x
    y: effect.from.y
    width: effect.from.width
    height: effect.from.height

    // The titlebar, laid out as the titlebar plugin lays its own out: buttons
    // from the right edge inwards, each glyph at 0.62 of its button.
    Rectangle {
      id: bar

      readonly property var look: effect.titlebar || ({})
      readonly property real button: Number(look.button) || 0

      visible: effect.barHeight > 0
      width: parent.width
      height: effect.barHeight
      color: look.color || "transparent"

      Repeater {
        model: bar.visible && Array.isArray(bar.look.icons) ? bar.look.icons : []

        delegate: Text {
          required property int index
          required property string modelData

          x: bar.width - (Number(bar.look.padding) || 0) - (index + 1) * ((Number(bar.look.buttonPadding) || 0) + bar.button)
          y: (bar.height - bar.button) / 2
          width: bar.button
          height: bar.button
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          textFormat: Text.PlainText
          text: modelData
          color: bar.look.text || "white"
          font.family: "sans"
          font.pixelSize: Math.round(bar.button * 0.62)
        }
      }
    }

    ScreencopyView {
      id: capture

      y: effect.barHeight
      width: parent.width
      height: parent.height - effect.barHeight
      live: false
      paintCursor: false

      onHasContentChanged: {
        if (!hasContent || !effect.busy) return
        if (effect.unfolding) {
          giveUp.stop()
          effect.flowing = true
          run.from = 1
          run.to = 0
          run.restart()
        } else {
          settle.restart()
        }
      }
    }
  }

  // A picture or a box that never arrives must not leave the window stuck:
  // each way out hands it back as it would have been without the effect.
  Timer {
    id: giveUp
    onTriggered: {
      if (!effect.busy) return
      if (effect.unfolding) effect.landed()
      else effect.captured()
      effect.finish()
    }
  }

  // The picture needs a frame on screen before the window under it goes, or
  // the gap between the two shows as a flicker.
  Timer {
    id: settle
    interval: 40
    onTriggered: {
      if (!effect.busy) return
      giveUp.stop()
      effect.captured()
      run.from = 0
      run.to = 1
      run.restart()
    }
  }

  // Hyprland fades the unfolded window in, and the picture fades out over it
  // in about the same time, so one turns into the other.
  NumberAnimation {
    id: settling
    target: effect
    property: "settled"
    from: 1
    to: 0
    duration: 280
    onFinished: effect.finish()
  }

  NumberAnimation {
    id: run
    target: effect
    property: "progress"
    // The curves above shape the motion; this only keeps time.
    duration: effect.duration
    onFinished: {
      if (!effect.unfolding) {
        effect.finish()
        return
      }
      effect.landed()
      settling.restart()
    }
  }

  Repeater {
    model: effect.busy && effect.flowing && capture.hasContent ? effect.strips : 0

    delegate: ShaderEffectSource {
      id: strip

      required property int index

      // Rows are counted from the far edge, so the strip nearest the dock
      // leads whichever way the window is going.
      readonly property real start: effect.backward ? 1 - (index + 1) / effect.strips : index / effect.strips
      readonly property real end: effect.backward ? 1 - index / effect.strips : (index + 1) / effect.strips
      readonly property real rowStart: Math.min(effect.rowAt(start), effect.rowAt(end))
      readonly property real rowEnd: Math.max(effect.rowAt(start), effect.rowAt(end))
      readonly property real squeeze: effect.pinchAt((rowStart + rowEnd) / 2)
      readonly property real sideStart: effect.boxSide + (effect.dockAcross - effect.landWidth / 2 - effect.boxSide) * squeeze
      readonly property real sideEnd: effect.boxSide + effect.boxBreadth + (effect.dockAcross + effect.landWidth / 2 - effect.boxSide - effect.boxBreadth) * squeeze
      // A sliver of overlap keeps rounding from opening seams between strips.
      readonly property real rowLength: rowEnd - rowStart + 0.75
      readonly property real rowBreadth: Math.max(1, sideEnd - sideStart)

      sourceItem: picture
      hideSource: true
      sourceRect: effect.sideways
        ? Qt.rect(index * picture.width / effect.strips, 0, picture.width / effect.strips, picture.height)
        : Qt.rect(0, index * picture.height / effect.strips, picture.width, picture.height / effect.strips)

      x: effect.sideways ? rowStart : sideStart
      y: effect.sideways ? sideStart : rowStart
      width: effect.sideways ? rowLength : rowBreadth
      height: effect.sideways ? rowBreadth : rowLength
      opacity: effect.fade * effect.settled
    }
  }
}
