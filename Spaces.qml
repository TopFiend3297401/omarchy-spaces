import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.Commons
import "Model.js" as Model

// Spaces -- Mission Control for Omarchy.
//
// A full-screen overlay showing every workspace as a monitor-shaped card, with
// each window drawn as a LIVE thumbnail positioned exactly where it sits on
// that workspace. Intended for a 3- and 4-finger swipe up; see README.md.
//
// WHY THIS IS PURE QML
//   Hyprland ships no overview effect, and the usual answer -- the hyprexpo
//   compositor plugin -- has to be compiled against Hyprland's headers and
//   rebuilt on every Hyprland update. That was rejected once already on this
//   machine as poor value on a rolling release. It turns out not to be needed:
//   Quickshell's ScreencopyView can capture a wlr Toplevel directly through
//   hyprland-toplevel-export-v1, which Hyprland 0.56.2 advertises. So the
//   thumbnails are real, live, and cost nothing to maintain.
//
//   The predecessor was a walker-based text picker. Omarchy 4 removed walker,
//   and that script's own header apologised for being a list rather than a
//   spatial grid. This is the spatial grid.
//
// ⚠️ HYPRLAND IS IN LUA MODE (Omarchy 4). The legacy dispatcher syntax is a
//   hard error -- `hyprctl dispatch workspace 2` returns
//   "')' expected near '2'". Quickshell's own HyprlandWorkspace.activate()
//   emits exactly that legacy form, so it CANNOT be used here. Everything
//   below goes through the Lua form instead, verified 2026-08-23:
//       hl.dsp.focus({ workspace = "2" })
//       hl.dsp.focus({ window = "address:0x..." })
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property int selected: 0
  property int columns: 1

  // Fixed light palette: the scrim is near-black whatever the theme is, so the
  // themed foreground (which may itself be dark) cannot be trusted on it.
  readonly property color onScrim: "white"
  readonly property color onScrimDim: Qt.rgba(1, 1, 1, 0.55)
  readonly property color onScrimFaint: Qt.rgba(1, 1, 1, 0.10)

  readonly property var spaces: {
    var out = []
    var vals = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < vals.length; i++) {
      // Negative ids are Hyprland's special/scratchpad workspaces. They are not
      // "spaces" in the macOS sense and have no place in the grid.
      if (vals[i] && vals[i].id > 0) out.push(vals[i])
    }
    out.sort(function(a, b) { return a.id - b.id })
    return out
  }

  function open(payloadJson) {
    // lastIpcObject is what carries window geometry, and it is only as fresh as
    // the last refresh. Without these two the first open after a window moves
    // draws the OLD layout, which is worse than drawing none.
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()

    var cur = Hyprland.focusedWorkspace
    root.selected = 0
    if (cur) {
      for (var i = 0; i < root.spaces.length; i++)
        if (root.spaces[i].id === cur.id) { root.selected = i; break }
    }
    root.opened = true
    // The surface is instantiated hidden, so `focus: true` is evaluated before
    // it is mapped and Escape would land nowhere. Re-acquire after mapping.
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  function close() { root.opened = false }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide("jamie.spaces")
    else root.close()
  }

  function focusWorkspace(id) {
    Quickshell.execDetached(["hyprctl", "dispatch",
      'hl.dsp.focus({ workspace = "' + id + '" })'])
    root.dismiss()
  }

  // ⚠️ Quickshell hands out the address WITHOUT the "0x" prefix.
  // HyprlandToplevel::addressStr() is `QString::number(mAddress, 16)`, so it
  // reads "5624d1d04a80" where Hyprland's window selector wants
  // "address:0x5624d1d04a80". Getting this wrong fails SILENTLY in the worst
  // possible way: hyprctl returns `warning: hl.focus: window not found` and
  // exit status 0, execDetached discards it, and the overlay closes anyway --
  // so clicking a window looked exactly like clicking a window that then did
  // nothing. Normalise rather than assume either form.
  function focusWindow(address) {
    if (!address) return
    var addr = String(address)
    if (addr.indexOf("0x") !== 0) addr = "0x" + addr
    Quickshell.execDetached(["hyprctl", "dispatch",
      'hl.dsp.focus({ window = "address:' + addr + '" })'])
    root.dismiss()
  }

  function activateSelected() {
    var s = root.spaces[root.selected]
    if (s) root.focusWorkspace(s.id)
  }

  PanelWindow {
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "jamie-spaces"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.93)
      MouseArea { anchors.fill: parent; onClicked: root.dismiss() }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true

      Keys.onEscapePressed: root.dismiss()
      Keys.onReturnPressed: root.activateSelected()
      Keys.onEnterPressed: root.activateSelected()
      Keys.onLeftPressed:  root.selected = Model.move(root.selected, root.spaces.length, root.columns, -1, 0)
      Keys.onRightPressed: root.selected = Model.move(root.selected, root.spaces.length, root.columns,  1, 0)
      Keys.onUpPressed:    root.selected = Model.move(root.selected, root.spaces.length, root.columns, 0, -1)
      Keys.onDownPressed:  root.selected = Model.move(root.selected, root.spaces.length, root.columns, 0,  1)
      Keys.onPressed: function(e) {
        // Number keys jump straight to a workspace, the way the Super+N binds do.
        if (e.key >= Qt.Key_1 && e.key <= Qt.Key_9) {
          root.focusWorkspace(e.key - Qt.Key_0)
          e.accepted = true
          return
        }
        // Space activates the selection, same as Enter. Handled here rather
        // than with Keys.onSpacePressed (which does not exist) and deliberately
        // in the SAME handler as the digits, so there is one place that decides
        // what a keypress means.
        if (e.key === Qt.Key_Space) {
          root.activateSelected()
          e.accepted = true
        }
      }

      // ---- header -------------------------------------------------------
      Column {
        id: header
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Style.space(48)
        spacing: Style.space(6)

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: "SPACES"
          color: root.onScrimDim
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          font.letterSpacing: 4
        }
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          text: root.spaces.length + (root.spaces.length === 1 ? " workspace" : " workspaces")
          color: Qt.rgba(1, 1, 1, 0.3)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }

      // ---- the grid -----------------------------------------------------
      Item {
        id: gridBox
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: header.bottom
        anchors.topMargin: Style.space(36)
        anchors.bottom: footer.top
        anchors.bottomMargin: Style.space(24)
        width: parent.width - Style.space(96)

        readonly property int gap: Style.space(28)
        readonly property int count: root.spaces.length
        readonly property int cols: Model.columnsFor(count, width, gap, Style.space(260))
        readonly property int rows: Model.rowsFor(count, cols)

        // The card aspect follows the focused monitor. Every output on this
        // machine is 16:9, and mixing aspects in one grid would look broken
        // anyway, so one ratio for the whole grid is the honest simplification.
        readonly property real aspect: {
          var m = Hyprland.focusedMonitor
          if (m && m.width > 0 && m.height > 0) return m.width / m.height
          return 16 / 9
        }

        // Cap the card so a two-workspace grid does not balloon into two
        // half-screen panes -- at that size it reads as a window switcher
        // rather than a map of the desktop.
        readonly property real maxCard: Math.min(Style.space(560), width * 0.42)

        readonly property var card: Model.cardSize(
          Math.min(maxCard, (width - gap * (cols - 1)) / cols),
          (height - gap * (rows - 1)) / rows,
          aspect)

        onColsChanged: root.columns = cols
        Component.onCompleted: root.columns = cols

        Grid {
          anchors.centerIn: parent
          columns: gridBox.cols
          spacing: gridBox.gap

          Repeater {
            model: root.spaces

            delegate: Item {
              id: cardRoot
              required property var modelData
              required property int index

              readonly property bool isSelected: index === root.selected
              readonly property bool isCurrent: Hyprland.focusedWorkspace
                && Hyprland.focusedWorkspace.id === modelData.id
              readonly property var mon: modelData.monitor
              // Window geometry is in LOGICAL coordinates, so a scaled output
              // must be divided down before it can be compared to `at`/`size`.
              readonly property real monW: mon && mon.width > 0
                ? mon.width / (mon.scale > 0 ? mon.scale : 1) : 1920
              readonly property real monH: mon && mon.height > 0
                ? mon.height / (mon.scale > 0 ? mon.scale : 1) : 1080

              width: gridBox.card.w
              height: gridBox.card.h + Style.space(26)

              // Lift the hovered/selected card. Small, but it is what makes the
              // grid feel like a set of objects rather than a picture of one.
              scale: isSelected ? 1.04 : (cardMouse.containsMouse ? 1.02 : 1.0)
              Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }

              Rectangle {
                id: canvas
                width: gridBox.card.w
                height: gridBox.card.h
                radius: Style.space(10)
                clip: true
                color: Qt.rgba(1, 1, 1, 0.045)
                border.width: cardRoot.isSelected ? 2 : 1
                border.color: cardRoot.isSelected ? Color.accent
                            : cardRoot.isCurrent  ? Qt.rgba(1, 1, 1, 0.45)
                                                  : root.onScrimFaint
                Behavior on border.color { ColorAnimation { duration: 130 } }

                MouseArea {
                  id: cardMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  onEntered: root.selected = cardRoot.index
                  onClicked: root.focusWorkspace(cardRoot.modelData.id)
                }

                Text {
                  anchors.centerIn: parent
                  visible: cardRoot.modelData.toplevels.values.length === 0
                  text: "Empty"
                  color: Qt.rgba(1, 1, 1, 0.22)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }

                // ---- the windows, placed where they actually are ----------
                Repeater {
                  model: cardRoot.modelData.toplevels

                  delegate: Item {
                    required property var modelData

                    readonly property var ipc: modelData.lastIpcObject
                    readonly property var rect: Model.windowRect(ipc, cardRoot.mon)
                    readonly property real sx: canvas.width / cardRoot.monW
                    readonly property real sy: canvas.height / cardRoot.monH

                    visible: rect !== null && !(ipc && ipc.hidden === true)
                    x: rect ? rect.x * sx : 0
                    y: rect ? rect.y * sy : 0
                    width: rect ? Math.max(2, rect.w * sx) : 0
                    height: rect ? Math.max(2, rect.h * sy) : 0

                    Rectangle {
                      anchors.fill: parent
                      radius: Style.space(4)
                      clip: true
                      color: Qt.rgba(0, 0, 0, 0.55)
                      border.width: 1
                      border.color: winMouse.containsMouse
                        ? Color.accent : Qt.rgba(1, 1, 1, 0.14)

                      // The live thumbnail. captureSource wants the wlr
                      // Toplevel, NOT the HyprlandToplevel -- `.wayland` is the
                      // bridge between the two.
                      ScreencopyView {
                        id: thumb
                        anchors.fill: parent
                        anchors.margins: 1
                        captureSource: modelData.wayland
                        live: root.opened
                        paintCursor: false
                        visible: hasContent
                      }

                      // Fallback for any window screencopy will not hand over
                      // -- Hyprland does not render windows on inactive
                      // workspaces, so those can legitimately arrive empty.
                      // A labelled placeholder still answers "what is over
                      // there", which is the whole point of the overview.
                      Column {
                        anchors.centerIn: parent
                        visible: !thumb.hasContent
                        spacing: Style.space(4)
                        width: parent.width - Style.space(8)

                        IconImage {
                          anchors.horizontalCenter: parent.horizontalCenter
                          implicitSize: Math.min(Style.space(28),
                                                 Math.max(8, parent.width * 0.35))
                          source: {
                            var app = ipc && ipc.class ? ipc.class : ""
                            var e = app ? DesktopEntries.heuristicLookup(app) : null
                            return e && e.icon ? Quickshell.iconPath(e.icon, true) : ""
                          }
                          visible: source !== ""
                        }
                        Text {
                          width: parent.width
                          horizontalAlignment: Text.AlignHCenter
                          text: ipc && ipc.class ? ipc.class : (modelData.title || "")
                          color: Qt.rgba(1, 1, 1, 0.6)
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                          elide: Text.ElideRight
                        }
                      }

                      // Title strip on hover. A thumbnail at this scale is
                      // recognisable but not readable, so the name has to be
                      // available without a click.
                      Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 1
                        height: Math.min(parent.height * 0.34, Style.space(20))
                        color: Qt.rgba(0, 0, 0, 0.78)
                        opacity: winMouse.containsMouse ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 110 } }
                        Text {
                          anchors.fill: parent
                          anchors.leftMargin: Style.space(5)
                          anchors.rightMargin: Style.space(5)
                          verticalAlignment: Text.AlignVCenter
                          text: modelData.title || (ipc && ipc.class ? ipc.class : "")
                          color: "white"
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                          elide: Text.ElideRight
                        }
                      }

                      MouseArea {
                        id: winMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.focusWindow(modelData.address)
                      }
                    }
                  }
                }
              }

              // ---- caption --------------------------------------------------
              Row {
                anchors.top: canvas.bottom
                anchors.topMargin: Style.space(8)
                anchors.horizontalCenter: canvas.horizontalCenter
                spacing: Style.space(7)

                Rectangle {
                  width: Style.space(18); height: Style.space(18)
                  radius: width / 2
                  anchors.verticalCenter: parent.verticalCenter
                  color: cardRoot.isCurrent ? Color.accent : Qt.rgba(1, 1, 1, 0.13)
                  Text {
                    anchors.centerIn: parent
                    text: cardRoot.modelData.id
                    color: cardRoot.isCurrent ? Color.background : root.onScrimDim
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
                Text {
                  anchors.verticalCenter: parent.verticalCenter
                  text: {
                    var n = cardRoot.modelData.toplevels.values.length
                    return n === 0 ? "empty" : n + (n === 1 ? " window" : " windows")
                  }
                  color: cardRoot.isSelected ? root.onScrim : Qt.rgba(1, 1, 1, 0.34)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }
            }
          }
        }
      }

      // ---- footer hint --------------------------------------------------
      Text {
        id: footer
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Style.space(40)
        text: "click a space to switch  ·  click a window to focus it  ·  1–9 jump  ·  space / enter select  ·  swipe down or esc to close"
        color: Qt.rgba(1, 1, 1, 0.26)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      // Fade + settle on open. Cheap, and it sells the whole thing.
      opacity: root.opened ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
      transform: Scale {
        origin.x: keyCatcher.width / 2
        origin.y: keyCatcher.height / 2
        xScale: root.opened ? 1 : 0.97
        yScale: root.opened ? 1 : 0.97
        Behavior on xScale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        Behavior on yScale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
      }
    }
  }
}
