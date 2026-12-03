import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Prefer the shared Personal Agents Drawer. Preserve standalone Odotsy as a fallback.
BarWidget {
  id: root
  moduleName: "xavier-castro.odotsy"

  // Dropdown geometry, monitor-local. Handed to bin/dots-toggle on every click.
  readonly property int dropWidth: Number(setting("width", 480))
  readonly property int dropHeight: Math.round((screen ? screen.height : 1200) * Number(setting("heightPercent", 60)) / 100)
  readonly property int dropTop: (bar && bar.position === "top" ? barSize : 0) + Style.space(8)
  readonly property string avatar: String(setting("avatar", ""))
  readonly property string url: String(setting("url", "https://chatgpt.com/dots/home"))

  readonly property var screen: QsWindow.window ? QsWindow.window.screen : null
  readonly property string toggleBin: Qt.resolvedUrl("bin/dots-toggle").toString().replace("file://", "")
  readonly property string drawerBin: Qt.resolvedUrl("bin/dots-drawer").toString().replace("file://", "")
  readonly property string captureBin: Qt.resolvedUrl("bin/dots-capture").toString().replace("file://", "")
  readonly property bool dotBadgesEnabled: setting("dotBadges", false) === true
  readonly property string dotToastTitle: String(setting("dotToastTitle", "dot")).slice(0, 64)
  readonly property string badgeBin: Qt.resolvedUrl("bin/dots-notifications").toString().replace("file://", "")
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/"
  property int dotAlertCount: 0
  readonly property int badgeCount: dotAlertCount + (unreadLocal ? 1 : 0)
  property string localStatus: "idle"
  readonly property bool thinking: localStatus === "running" || drawer.running || standalone.running
  // Ambient expressions are decoration only, never a ChatGPT activity signal.
  readonly property bool ambientMotion: setting("ambientMotion", true) === true
  readonly property bool ambientReady: ambientMotion && visible && !thinking && !actionsOpen
                                       && Style.duration(160) > 0 && portrait.status === Image.Ready
  property int idlePose: 0 // neutral, blink, look left, look right
  property int nextIdlePose: 1

  onAmbientReadyChanged: {
    if (ambientReady) idleWait.restart()
    else {
      idleWait.stop()
      idleReset.stop()
      idlePose = 0
    }
  }

  Timer {
    id: idleWait
    interval: 3500
    onTriggered: {
      if (!root.ambientReady) return
      root.idlePose = root.nextIdlePose === 1 && root.avatar !== "" ? 2 : root.nextIdlePose
      root.nextIdlePose = root.nextIdlePose === 1
                         ? (Math.random() < 0.5 ? 2 : 3) : 1
      idleReset.interval = root.idlePose === 1 ? 135 : 460
      idleReset.restart()
    }
  }

  Timer {
    id: idleReset
    onTriggered: {
      root.idlePose = 0
      if (!root.ambientReady) return
      idleWait.interval = 5500 + Math.floor(Math.random() * 4500)
      idleWait.restart()
    }
  }

  property bool unreadLocal: false
  property bool actionsOpen: false
  property bool dropped: false

  function close() { actionsOpen = false }

  function queueBadge() {
    if (dotBadgesEnabled) badgeRefresh.restart()
  }
  onDotBadgesEnabledChanged: {
    if (dotBadgesEnabled) queueBadge()
    else dotAlertCount = 0
  }
  onDotToastTitleChanged: queueBadge()
  Component.onCompleted: queueBadge()

  Timer {
    id: badgeRefresh
    interval: 150
    onTriggered: {
      if (badgeRead.running || badgeClear.running) { restart(); return }
      if (root.dotBadgesEnabled) badgeRead.running = true
    }
  }
  Timer {
    // Fallback for Quickshell builds that miss an atomic rename.
    interval: 15000
    repeat: true
    running: root.dotBadgesEnabled
    onTriggered: root.queueBadge()
  }
  FileView {
    path: root.dotBadgesEnabled ? root.stateDir + "omarchy/notifications/live.json" : ""
    watchChanges: root.dotBadgesEnabled
    printErrors: false
    onFileChanged: root.queueBadge()
  }
  FileView {
    path: root.dotBadgesEnabled ? root.stateDir + "omarchy/notifications/history.json" : ""
    watchChanges: root.dotBadgesEnabled
    printErrors: false
    onFileChanged: root.queueBadge()
  }
  Process {
    id: badgeRead
    command: [root.badgeBin, "count", root.dotToastTitle]
    stdout: StdioCollector { id: badgeOutput; waitForEnd: true }
    onExited: function(code) {
      var raw = badgeOutput.text.trim()
      if (!root.dotBadgesEnabled || badgeClear.running) return
      root.dotAlertCount = code === 0 && /^[0-9]{1,3}$/.test(raw) ? Math.min(100, Number(raw)) : 0
    }
  }
  Process {
    id: badgeClear
    command: [root.badgeBin, "clear", root.dotToastTitle]
    onExited: function(code) {
      if (code === 0) root.dotAlertCount = 0
      root.queueBadge()
    }
  }

  Process {
    id: drawer
    command: [root.drawerBin]
    onExited: function(code) { if (code !== 0) root.toggleStandalone() }
  }

  Process {
    id: standalone
  }

  Process {
    id: localCapture
    command: [root.captureBin]
    onExited: function(code) {
      root.localStatus = code === 0 ? "done" : "failed"
      root.unreadLocal = true
      Quickshell.execDetached(["notify-send", "Odotsy",
        code === 0 ? "Window captured locally. Attach the PNG to your chat only if you want to share it."
                   : "Could not capture the active window. Focus an app window and try again."])
    }
  }

  function beginCapture() {
    if (localCapture.running) return
    actionsOpen = false
    localStatus = "running"
    localCapture.running = true
  }
  property int centerX: 0

  function toggleStandalone() {
    centerX = Math.round(button.mapToItem(null, button.width / 2, 0).x)
    if (standalone.running) return
    standalone.command = [toggleBin, String(centerX), String(dropTop), String(dropWidth), String(dropHeight), url]
    standalone.running = true
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "activespecial") return
      var parts = event.data.split(",")
      if (root.screen && parts[1] === root.screen.name) root.dropped = parts[0] === "special:dots"
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    fixedWidth: icon.width + 2 * scaledHorizontalMargin
    hasVisualContent: true
    tooltipText: root.localStatus === "running" ? "Dots: capturing a window"
                 : root.thinking ? "Dots: opening"
                 : root.dotAlertCount > 0 ? "Dots: new desktop alerts"
                 : root.localStatus === "done" ? "Dots: local capture complete"
                 : root.localStatus === "failed" ? "Dots: local capture failed" : "Dots"
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.actionsOpen = !root.actionsOpen
      else if (mouseButton === Qt.LeftButton) {
        root.actionsOpen = false
        if (!drawer.running && !standalone.running) drawer.running = true
      }
    }

    Item {
      id: icon
      anchors.centerIn: parent
      width: Math.round(button.barSize * 0.75)
      height: width

      Item {
        id: cloud
        anchors.fill: parent
        rotation: root.idlePose === 2 ? -5 : root.idlePose === 3 ? 5 : 0
        Behavior on rotation {
          NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
        }
        Image {
          id: portrait
          anchors.fill: parent
          smooth: true
          mipmap: true
          source: root.avatar !== "" ? "file://" + root.avatar.replace(/^~/, Quickshell.env("HOME")) : Qt.resolvedUrl("dots.png")
        }

        // The eyelids line up with the bundled 256px portrait only.
        Repeater {
          model: root.avatar === "" ? 2 : 0
          delegate: Rectangle {
            required property int index
            x: (index === 0 ? 123 : 163) * cloud.width / 256
            y: 88 * cloud.height / 256
            width: 26 * cloud.width / 256
            height: 41 * cloud.height / 256
            radius: 3 * cloud.width / 256
            color: index === 0 ? "#e8e9fa" : "#e6e8f9"
            opacity: root.idlePose === 1 ? 1 : 0
            visible: opacity > 0
            antialiasing: true
            Behavior on opacity {
              NumberAnimation { duration: Style.duration(55); easing.type: Easing.OutCubic }
            }
            Rectangle {
              anchors.centerIn: parent
              width: 18 * cloud.width / 256
              height: Math.max(0.65, 5 * cloud.height / 256)
              radius: height / 2
              color: "#343545"
              antialiasing: true
            }
          }
        }
      }
    }
  }

  Rectangle {
    parent: icon
    anchors.centerIn: parent
    width: icon.width + 4
    height: width
    radius: width / 2
    color: "transparent"
    border.width: 1
    border.color: Commons.Color.foreground
    visible: root.thinking
    SequentialAnimation on opacity {
      running: root.thinking && Style.duration(250) > 0
      loops: Animation.Infinite
      NumberAnimation { from: 1; to: 0.25; duration: Style.duration(250) }
      NumberAnimation { from: 0.25; to: 1; duration: Style.duration(250) }
    }
  }

  Row {
    parent: icon
    anchors.horizontalCenter: parent.horizontalCenter
    y: parent.height * 0.64
    spacing: 1
    visible: root.thinking
    Repeater {
      model: 3
      delegate: Rectangle {
        required property int index
        width: Math.max(2, Math.round(icon.width * 0.10))
        height: width
        radius: width / 2
        color: "#30364b"
        SequentialAnimation on opacity {
          running: root.thinking && Style.duration(250) > 0
          loops: Animation.Infinite
          PauseAnimation { duration: Style.duration(index * 90) }
          NumberAnimation { from: 0.25; to: 1; duration: Style.duration(190) }
          NumberAnimation { from: 1; to: 0.25; duration: Style.duration(190) }
          PauseAnimation { duration: Style.duration((2 - index) * 90) }
        }
      }
    }
  }

  Rectangle {
    parent: icon
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    width: Math.max(6, icon.width * 0.32)
    height: width
    radius: width / 2
    color: root.localStatus === "done" ? "#65d889" : "#ff906a"
    border.color: Commons.Color.background
    border.width: 1
    visible: root.localStatus === "done" || root.localStatus === "failed"
  }

  Rectangle {
    parent: icon
    anchors.right: parent.right
    anchors.top: parent.top
    width: root.badgeCount >= 10 ? 12 : Math.max(9, icon.width * 0.42)
    height: width
    radius: width / 2
    color: Commons.Color.foreground
    border.color: Commons.Color.background
    border.width: 1
    visible: root.badgeCount > 0
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.badgeCount >= 10 ? "9+" : String(root.badgeCount)
      font.pixelSize: root.badgeCount >= 10 ? 6 : Math.max(7, parent.width - 3)
      color: Commons.Color.background
    }
  }

  PopupCard {
    id: actions
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.actionsOpen
    contentWidth: actions.fittedContentWidth(Style.space(264))
    contentHeight: actions.fittedContentHeight(actionGroup.implicitHeight)
    Column {
      id: actionGroup
      width: parent.width
      spacing: Style.space(8)
      Text {
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: root.localStatus === "done"
          ? "Window saved privately in Pictures → Odotsy. Attach it to Dot only if you want to share it."
          : root.localStatus === "failed" ? "Capture failed. Focus an app window and try again."
          : "Take a local snapshot of the focused app. Nothing is uploaded."
        color: Commons.Color.foreground
      }
      Repeater {
        model: root.dotBadgesEnabled ? ["Capture focused window…", "Clear local indicator", "Clear Dot alerts"]
                                     : ["Capture focused window…", "Clear local indicator"]
        delegate: Rectangle {
          required property string modelData
          required property int index
          width: actionGroup.width
          height: Style.space(32)
          radius: Style.space(5)
          color: actionMouse.containsMouse ? Commons.Util.alpha(Commons.Color.foreground, 0.14) : "transparent"
          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            color: Commons.Color.foreground
            textFormat: Text.PlainText
            text: modelData
          }
          MouseArea {
            id: actionMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (index === 0) root.beginCapture()
              else if (index === 1 && !localCapture.running) { root.unreadLocal = false; root.localStatus = "idle" }
              else if (index === 2 && !badgeClear.running) badgeClear.running = true
            }
          }
        }
      }
    }
  }

  PanelWindow {
    id: popTab
    visible: root.dropped && root.screen !== null
    screen: root.screen
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "telep-dots-popout"
    anchors { top: true; left: true }
    implicitWidth: tabLabel.implicitWidth + Style.space(20)
    implicitHeight: tabLabel.implicitHeight + Style.space(10)
    margins {
      left: Math.max(0, Math.min((root.screen ? root.screen.width : 0) - root.dropWidth, root.centerX - root.dropWidth / 2)) + root.dropWidth - implicitWidth
      top: root.dropTop + root.dropHeight + Style.space(4)
    }

    Rectangle {
      anchors.fill: parent
      radius: Style.space(6)
      color: root.bar ? root.bar.background : Commons.Color.background
      border.width: 1
      border.color: Qt.darker(tabLabel.color, 2)

      Text {
        id: tabLabel
        anchors.centerIn: parent
        text: "󰏋  pop out"
        color: root.bar ? root.bar.barForeground : Commons.Color.foreground
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: Quickshell.execDetached([root.toggleBin, "popout"])
      }
    }
  }
}
