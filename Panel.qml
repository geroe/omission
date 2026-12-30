import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Bar widget for a Transmission server, local or on another host: total
// download/upload speed in the bar, the active downloads in a panel, and a
// settings page for the server address and login.
Panel {
  id: root
  moduleName: "geroe.omission"
  ipcTarget: "geroe.omission"

  readonly property string glyphDown: "\u{F0045}"
  readonly property string glyphUp: "\u{F005D}"
  readonly property string glyphDownload: "\u{F01DA}"
  readonly property string glyphCog: "\u{F0493}"
  readonly property string glyphAlert: "\u{F0028}"

  readonly property string configDir: Quickshell.env("HOME") + "/.local/state/omarchy/omission"
  readonly property string configName: "config.json"

  // Saved server settings. The login sits beside the address in one 0600 file
  // under ~/.local/state, never in shell.json.
  property var config: ({ url: "", username: "", password: "" })
  property bool configLoaded: false
  readonly property bool configured: Model.rpcUrl(config.url) !== ""

  // "idle" until the first answer, then "ok", "unreachable", "badLogin" or "error".
  property string status: "idle"
  property real downSpeed: 0
  property real upSpeed: 0
  property int totalRunning: 0
  property var running: []

  property bool showSettings: false
  property string settingsMessage: ""
  property bool awaitingSaveResult: false
  property string draftUrl: ""
  property string draftUser: ""
  property string draftPass: ""
  property bool passRevealed: false

  property string sessionId: ""
  readonly property int maxReply: 4000000
  property bool busy: false
  property string pendingWriteText: ""

  readonly property bool hasError: status === "unreachable" || status === "badLogin" || status === "error"
  readonly property bool idleNow: status === "ok" && downSpeed === 0 && upSpeed === 0
  readonly property color textColor: Commons.Color.popups.text
  readonly property color dimColor: Qt.darker(Commons.Color.popups.text, 1.55)

  signal draftReset()

  // The rows are updated in place so a poll doesn't rebuild every delegate.
  ListModel { id: runModel }

  function syncRunning(list) {
    for (var i = 0; i < list.length; i++) {
      var item = { name: list[i].name, queued: list[i].queued, percent: list[i].percent, rate: list[i].rate, eta: list[i].eta }
      if (i < runModel.count) runModel.set(i, item)
      else runModel.append(item)
    }
    if (runModel.count > list.length) runModel.remove(list.length, runModel.count - list.length)
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // -- config ---------------------------------------------------------------

  function resetDraft() {
    draftUrl = config.url
    draftUser = config.username
    draftPass = config.password
    passRevealed = false
    settingsMessage = ""
    draftReset()
  }

  function saveSettings() {
    if (Model.rpcUrl(draftUrl) === "") {
      settingsMessage = "badUrl"
      return
    }
    config = {
      url: Model.normalizeBase(draftUrl),
      username: draftUser,
      password: draftPass
    }
    pendingWriteText = Model.serializeConfig(config)
    writeProc.command = Model.atomicWriteCmd(configDir, configName, Model.utf8ByteLength(pendingWriteText))
    writeProc.running = true
    sessionId = ""
    status = "idle"
    settingsMessage = "connecting"
    awaitingSaveResult = true
    Qt.callLater(poll)
  }

  FileView {
    id: configFile
    path: root.configDir + "/" + root.configName
    watchChanges: false
    printErrors: false
    onLoaded: {
      root.config = Model.parseConfig(text())
      root.configLoaded = true
      root.resetDraft()
      root.poll()
    }
    onLoadFailed: root.configLoaded = true
  }

  Process {
    id: writeProc
    running: false
    stdinEnabled: true
    onRunningChanged: if (running) write(root.pendingWriteText)
    onExited: root.pendingWriteText = ""
  }

  // -- talking to the server --------------------------------------------------

  function rpc(body, done, retried) {
    var url = Model.rpcUrl(config.url)
    if (url === "") { done(0, ""); return }
    var xhr = new XMLHttpRequest()
    xhr.open("POST", url)
    xhr.timeout = 8000
    xhr.setRequestHeader("Content-Type", "application/json")
    var auth = Model.basicAuth(config.username, config.password)
    if (auth !== "") xhr.setRequestHeader("Authorization", auth)
    if (sessionId !== "") xhr.setRequestHeader("X-Transmission-Session-Id", sessionId)
    var finished = false
    xhr.onreadystatechange = function() {
      if (finished) return
      // Checked while the reply is still arriving, so an oversized one is cut
      // off instead of being buffered whole in the shell.
      if ((xhr.readyState === XMLHttpRequest.HEADERS_RECEIVED
            && Number(xhr.getResponseHeader("Content-Length")) > maxReply)
          || (xhr.readyState === XMLHttpRequest.LOADING && xhr.responseText.length > maxReply)) {
        finished = true
        var code = xhr.status
        // Aborting from inside this callback can crash Qt, so do it just after.
        Qt.callLater(function() { xhr.abort() })
        done(code, "")
        return
      }
      if (xhr.readyState !== XMLHttpRequest.DONE) return
      finished = true
      if (xhr.status === 409 && !retried) {
        // Transmission hands out its session id on the first, refused request.
        var id = xhr.getResponseHeader("X-Transmission-Session-Id") || ""
        if (/^[A-Za-z0-9]{1,128}$/.test(id)) {
          sessionId = id
          rpc(body, done, true)
          return
        }
      }
      var text = String(xhr.responseText || "")
      done(xhr.status, text.length > maxReply ? "" : text)
    }
    xhr.send(JSON.stringify(body))
  }

  function poll() {
    if (!configured || busy) return
    busy = true
    rpc({
      method: "torrent-get",
      arguments: { fields: ["id", "name", "status", "percentDone", "rateDownload", "rateUpload", "eta"] }
    }, function(code, text) {
      busy = false
      if (code === 200) {
        var parsed = Model.parseTorrents(text)
        if (parsed) {
          downSpeed = parsed.down
          upSpeed = parsed.up
          totalRunning = parsed.total
          running = parsed.running
          syncRunning(parsed.running)
          status = "ok"
          if (awaitingSaveResult) {
            awaitingSaveResult = false
            settingsMessage = ""
            showSettings = false
          }
          return
        }
        failed("error")
      } else if (code === 401) failed("badLogin")
      else if (code === 0) failed("unreachable")
      else failed("error")
    })
  }

  function failed(kind) {
    status = kind
    downSpeed = 0
    upSpeed = 0
    totalRunning = 0
    running = []
    syncRunning([])
    if (awaitingSaveResult) {
      awaitingSaveResult = false
      settingsMessage = kind
    }
  }

  Timer {
    interval: root.opened ? 2000 : 5000
    repeat: true
    running: root.configured
    onTriggered: root.poll()
  }

  // -- bar --------------------------------------------------------------------

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: if (opened) {
    if (!configured) showSettings = true
    if (showSettings) resetDraft()
    poll()
  }

  onShowSettingsChanged: if (showSettings) resetDraft()

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.hasError ? root.glyphAlert
      : (root.status === "ok"
        ? root.glyphDown + Model.formatSpeed(root.downSpeed, true) + " " + root.glyphUp + Model.formatSpeed(root.upSpeed, true)
        : root.glyphDownload)
    active: root.hasError
    dimmed: root.idleNow || !root.configured
    tooltipText: root.status === "ok"
      ? strings.t("tooltip") + "  " + root.glyphDown + Model.formatSpeed(root.downSpeed) + "  " + root.glyphUp + Model.formatSpeed(root.upSpeed)
      : strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.poll()
      else root.toggle()
    }
  }

  // -- panel ------------------------------------------------------------------

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(560))

    content: PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      blocked: urlField.activeFocus || userField.activeFocus || passField.activeFocus
      onCloseRequested: root.close()
      onMoveRequested: function(dx, dy) {
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY + dy * Style.space(60)))
      }
      onTextKey: function(t) {
        if (t === "s" || t === "S") root.showSettings = !root.showSettings
        else if (t === "r" || t === "R") root.poll()
      }

      Connections {
        target: root
        function onDraftReset() {
          urlField.text = root.draftUrl
          userField.text = root.draftUser
          passField.text = root.draftPass
        }
        function onShowSettingsChanged() {
          if (root.showSettings) Qt.callLater(function() { urlField.forceActiveFocus() })
          else keys.forceActiveFocus()
        }
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

      Column {
        id: column
        width: flick.width
        spacing: Style.space(10)

        // Header: title, server, settings toggle.
        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          Column {
            Layout.fillWidth: true
            spacing: Style.space(2)
            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t("title")
              color: root.textColor
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
              elide: Text.ElideRight
            }
            Text {
              id: serverLink
              // Only as wide as the text, so just the text is clickable.
              width: Math.min(implicitWidth, parent.width)
              visible: root.configured
              textFormat: Text.PlainText
              text: Model.hostLabel(root.config.url)
              color: linkArea.containsMouse ? Commons.Color.accent : root.dimColor
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.underline: true
              elide: Text.ElideRight

              MouseArea {
                id: linkArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var url = Model.normalizeBase(root.config.url)
                  if (url !== "") Quickshell.execDetached(["xdg-open", url])
                }
              }
            }
          }

          Button {
            iconText: root.showSettings ? "\u{F0141}" : root.glyphCog
            tooltipText: root.showSettings ? strings.t("back") : strings.t("settings")
            // Back out of settings only once there is a server to go back to.
            visible: !root.showSettings || root.configured
            onClicked: root.showSettings = !root.showSettings
          }
        }

        // Overview: summed speeds, then the active downloads.
        Column {
          width: parent.width
          spacing: Style.space(10)
          visible: !root.showSettings

          Row {
            spacing: Style.space(24)
            visible: root.status === "ok"

            Row {
              spacing: Style.space(6)
              Text {
                textFormat: Text.PlainText
                text: root.glyphDown
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
              }
              Column {
                Text {
                  textFormat: Text.PlainText
                  text: Model.formatSpeed(root.downSpeed)
                  color: root.textColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.subtitle
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: strings.t("download")
                  color: root.dimColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }

            Row {
              spacing: Style.space(6)
              Text {
                textFormat: Text.PlainText
                text: root.glyphUp
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
              }
              Column {
                Text {
                  textFormat: Text.PlainText
                  text: Model.formatSpeed(root.upSpeed)
                  color: root.textColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.subtitle
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: strings.t("upload")
                  color: root.dimColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }

          Text {
            width: parent.width
            visible: root.status !== "ok"
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: root.status === "unreachable" ? strings.t("unreachable")
              : root.status === "badLogin" ? strings.t("badLogin")
              : root.status === "error" ? strings.t("error")
              : (root.configured ? strings.t("connecting") : strings.t("notConfigured"))
            color: root.hasError ? Commons.Color.urgent : root.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Text {
            width: parent.width
            visible: root.status === "ok" && root.totalRunning === 0
            textFormat: Text.PlainText
            text: strings.t("nothingRunning")
            color: root.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Text {
            width: parent.width
            visible: root.status === "ok" && root.totalRunning > 0
            textFormat: Text.PlainText
            text: strings.tn("downloads", root.totalRunning).arg(Commons.I18n.formatNumber(root.totalRunning))
            color: root.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          Repeater {
            model: runModel

            delegate: Column {
              required property string name
              required property bool queued
              required property real percent
              required property real rate
              required property real eta
              visible: root.status === "ok"
              width: column.width
              spacing: Style.space(4)

              Text {
                id: nameText
                width: parent.width
                textFormat: Text.PlainText
                text: name
                color: root.textColor
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                elide: Text.ElideMiddle

                // Only a name that was cut gets a tooltip with the whole of it.
                MouseArea {
                  id: nameHover
                  anchors.fill: parent
                  hoverEnabled: true
                  acceptedButtons: Qt.NoButton
                }
                PanelToolTip {
                  visible: nameHover.containsMouse && nameText.truncated
                  text: nameText.text
                  delay: 600
                  width: Math.min(implicitWidth, Style.space(340))
                }
              }

              Rectangle {
                width: parent.width
                height: Math.max(3, Style.space(4))
                radius: height / 2
                color: Qt.rgba(root.textColor.r, root.textColor.g, root.textColor.b, 0.15)

                Rectangle {
                  width: parent.width * percent
                  height: parent.height
                  radius: parent.radius
                  color: queued ? root.dimColor : Commons.Color.accent
                  Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
                }
              }

              RowLayout {
                width: parent.width
                Text {
                  textFormat: Text.PlainText
                  text: Commons.I18n.formatNumber(Math.floor(percent * 100)) + "%"
                  color: root.dimColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
                Item { Layout.fillWidth: true }
                Text {
                  textFormat: Text.PlainText
                  text: queued ? strings.t("queued")
                    : (Model.formatEta(eta) !== "" ? strings.t("eta").arg(Model.formatEta(eta)) + "  " : "")
                      + Model.formatSpeed(rate)
                  color: root.dimColor
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }
        }

        Text {
          width: parent.width
          visible: !root.showSettings && root.status === "ok" && root.totalRunning > root.running.length
          textFormat: Text.PlainText
          text: strings.t("more").arg(Commons.I18n.formatNumber(root.totalRunning - root.running.length))
          color: root.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        // Settings: server address and login.
        Column {
          width: parent.width
          spacing: Style.space(8)
          visible: root.showSettings

          Text {
            textFormat: Text.PlainText
            text: strings.t("server")
            color: root.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          TextField {
            id: urlField
            width: parent.width
            placeholderText: strings.t("serverHint")
            onTextEdited: root.draftUrl = text
            onAccepted: userField.forceActiveFocus()
            Keys.onEscapePressed: if (root.configured) root.showSettings = false; else root.close()
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("username")
            color: root.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          TextField {
            id: userField
            width: parent.width
            onTextEdited: root.draftUser = text
            onAccepted: passField.forceActiveFocus()
            Keys.onEscapePressed: if (root.configured) root.showSettings = false; else root.close()
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t("password")
            color: root.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
          RowLayout {
            width: parent.width
            spacing: Style.space(6)
            TextField {
              id: passField
              Layout.fillWidth: true
              password: true
              revealed: root.passRevealed
              onTextEdited: root.draftPass = text
              onAccepted: root.saveSettings()
              Keys.onEscapePressed: if (root.configured) root.showSettings = false; else root.close()
            }
            Button {
              text: root.passRevealed ? strings.t("hide") : strings.t("show")
              onClicked: root.passRevealed = !root.passRevealed
            }
          }

          RowLayout {
            width: parent.width
            spacing: Style.space(8)
            Text {
              Layout.fillWidth: true
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: root.settingsMessage === "connecting" ? strings.t("connecting")
                : root.settingsMessage === "badUrl" ? strings.t("badUrl")
                : root.settingsMessage === "unreachable" ? strings.t("unreachable")
                : root.settingsMessage === "badLogin" ? strings.t("badLogin")
                : root.settingsMessage === "error" ? strings.t("error")
                : ""
              color: root.settingsMessage === "connecting" ? root.dimColor : Commons.Color.urgent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            Button {
              text: strings.t("save")
              bordered: true
              onClicked: root.saveSettings()
            }
          }
        }
      }
      }
    }
  }
}
