import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import qs.Commons
import qs.Ui

// Stands in for Body Debugger's own tray item: the app already paints the
// countdown ring into its StatusNotifierItem icon, so the widget only renders
// that pixmap bigger than the 16 px tray slot and adds the click actions.
//
// Clicks go through the app's own launch flags (`--trigger-now`,
// `--open-dashboard`): the running instance picks them up through its
// single-instance lock and the second process exits in under two seconds.
// Driving the tray menu entry directly is not an option: Electron answers the
// dbusmenu Event call with an error, so another process cannot click it.
BarWidget {
  id: root
  moduleName: "proto.body-debugger"

  readonly property string appPath: (Quickshell.env("HOME") || "~") + "/Applications/Body Debugger.AppImage"

  readonly property real iconSize: Math.max(12, Math.min(28, Number(setting("iconSize", 18))))

  // Electron registers one StatusNotifierItem per app and titles it with the
  // countdown text, so the title is the most stable handle across restarts.
  readonly property var trayItem: {
    var values = SystemTray.items ? SystemTray.items.values : []
    for (var i = 0; i < values.length; i++) {
      var item = values[i]
      if (!item) continue
      if (String(item.tooltipTitle || "").indexOf("Body Debugger") === 0) return item
    }
    return null
  }

  readonly property string hint: trayItem
    ? String(trayItem.tooltipTitle || trayItem.title || "Body Debugger")
    : "Body Debugger"

  function remind(): void {
    if (!reminder.running) reminder.running = true
  }

  function openDashboard(): void {
    if (!dashboard.running) dashboard.running = true
  }

  visible: trayItem !== null
  // The bar only shows a tooltip for a target that reports hover itself.
  readonly property bool tooltipHovered: visible && opacity > 0 && hoverArea.containsMouse
  implicitWidth: iconSize + Style.space(8)
  implicitHeight: barSize

  Image {
    anchors.centerIn: parent
    width: root.iconSize
    height: root.iconSize
    fillMode: Image.PreserveAspectFit
    // The app exposes a 32 px pixmap; decode at physical pixels so the ring
    // stays sharp instead of being upscaled by the compositor.
    sourceSize.width: Math.round(width * Screen.devicePixelRatio)
    sourceSize.height: Math.round(height * Screen.devicePixelRatio)
    source: root.trayItem ? String(root.trayItem.icon) : ""
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    onEntered: if (root.bar) root.bar.showTooltip(root, root.hint)
    onExited: if (root.bar) root.bar.hideTooltip(root)

    onClicked: function(mouse) {
      if (mouse.button === Qt.RightButton) root.openDashboard()
      else root.remind()
    }
  }

  Process {
    id: reminder
    command: [root.appPath, "--trigger-now"]
  }

  Process {
    id: dashboard
    command: [root.appPath, "--open-dashboard"]
  }
}
