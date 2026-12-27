import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Parsec bar widget with an anchored popup panel. All state comes from
// `bin/parsec-panel` (one process per refresh): the instances listed in
// ~/.config/parsec-multi/instances.json, whether each one runs, which
// window and workspace it has and whether it is connected to a host.
// Actions (launch / focus / stop / edit) go through the same script.
Panel {
  id: root
  moduleName: "erruviel.parsec"
  ipcTarget: "erruviel.parsec"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color dim: Qt.darker(barForeground, 1.4)
  readonly property color faint: Qt.rgba(barForeground.r, barForeground.g, barForeground.b, 0.25)

  readonly property string panelScript: Qt.resolvedUrl("../bin/parsec-panel").toString().replace(/^file:\/\//, "")

  property var info: ({})
  // A native game needs neither Parsec nor bubblewrap.
  readonly property bool hasNative: instances.some(function (i) { return i.native === true })
  readonly property bool installed: info.installed === true || hasNative
  readonly property bool hasBwrap: info.bwrap === true
  readonly property var instances: info.instances || []
  readonly property bool showCount: setting("showCount", true) !== false

  // One action in flight at a time; the affected row dims while it runs.
  property string busyName: ""

  // The instance being edited in the overlay: "+" for a new one, a name
  // for an existing one, "" when closed.
  property string editing: ""
  readonly property var macros: info.macros || []
  readonly property var mobs: info.mobs || []
  // The plugin's macros with their steps; the one being edited ("+" new).
  readonly property var macroDefs: info.macroDefs || []
  property string editingMacro: ""
  function macroDef(name) {
    for (var i = 0; i < macroDefs.length; i++) if (macroDefs[i].name === name) return macroDefs[i]
    return ({})
  }
  function macroUsers(name) {
    var out = []
    for (var i = 0; i < instances.length; i++) if (instances[i].macro === name) out.push(String(instances[i].label || instances[i].name))
    return out
  }
  function stepCount(def) { return (def.events || []).length }

  // The newest version: "behind" counts the commits this plugin is short of
  // GitHub, -1 when that cannot be told (a plugin copied in, not cloned).
  readonly property var updateState: info.update || ({})
  readonly property int updateBehind: updateState.behind === undefined ? -1 : updateState.behind
  readonly property bool updating: updateState.running === true
  property bool confirmingUpdate: false
  function entryFor(name) {
    for (var i = 0; i < instances.length; i++) if (instances[i].name === name) return instances[i]
    return ({})
  }

  readonly property int runningCount: {
    var n = 0
    for (var i = 0; i < instances.length; i++) if (instances[i].running) n++
    return n
  }
  readonly property int connectedCount: {
    var n = 0
    for (var i = 0; i < instances.length; i++) if (instances[i].connected) n++
    return n
  }

  readonly property string statusText: {
    if (!installed) return strings.t("status.notInstalled")
    if (!hasBwrap && !hasNative) return strings.t("status.noBwrap")
    if (instances.length === 0) return strings.t("status.none")
    return strings.t("status.summary")
      .arg(Commons.I18n.formatNumber(runningCount))
      .arg(Commons.I18n.formatNumber(connectedCount))
  }

  // -------------------------------------------------------------- refresh ---
  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  function updateInfo(raw) {
    try {
      var next = JSON.parse(raw)
      if (next && typeof next === "object") info = next
    } catch (e) {}
  }

  // -------------------------------------------------------------- actions ---
  function runAction(args, name) {
    if (actionProc.running) return
    busyName = name || ""
    actionProc.command = [root.panelScript].concat(args)
    actionProc.running = true
  }

  // Launching switches to the instance's workspace, so the panel gets out
  // of the way first.
  function launch(inst) {
    if (busyName !== "") return
    root.close()
    runAction(["launch", inst.name], inst.name)
  }

  function focusInstance(inst) {
    if (busyName !== "") return
    root.close()
    runAction(["focus", inst.name], inst.name)
  }

  function stopInstance(inst) {
    if (busyName !== "") return
    runAction(["stop", inst.name], inst.name)
  }

  // The instance's macro, one player per window. Starting it leaves the
  // panel up: the player waits until that window has focus anyway.
  function toggleMacro(inst) {
    if (busyName !== "") return
    runAction(["macro-toggle", inst.name], inst.name)
  }

  // parsec-guard on the instance's own X server: "spot" keeps the character
  // on the Mimics and the Gamekeeper where it stands, "level" hunts the
  // taught mobs within range. One per instance: starting one stops the other.
  function toggleGuard(inst, mode) {
    if (busyName !== "") return
    runAction(["guard-toggle", inst.name, mode], inst.name)
  }

  // parsec-guard learns the mob the instance's character is looking at.
  // Takes the newest plugin, omarchy-macro and hotkeys, puts the guards back
  // on the new code between fights and reloads the bar. It runs detached (it
  // replaces the script it was started from), so there is no row to dim.
  function runUpdate() {
    confirmingUpdate = false
    runAction(["update"], "")
  }

  function teachMob(inst) {
    if (busyName !== "") return
    runAction(["mob-teach", inst.name], inst.name)
  }

  // Follow mode (F6) runs after these: names over the heads of characters,
  // taught with Shift+F6 beside them.
  readonly property var leaders: info.leaders || []

  // One row per mob taught several times (seven Snow Gorgons on vm2 were seven
  // rows): same instance, a name of the same colour and width. Forget takes
  // them all.
  readonly property var mobGroups: {
    var groups = []
    for (var i = 0; i < mobs.length; i++) {
      var m = mobs[i]
      var g = null
      for (var k = 0; k < groups.length && !g; k++) {
        var f = groups[k].mob
        var dh = Math.abs(Number(f.hue || 0) - Number(m.hue || 0)) % 360
        if (String(f.instance || "") === String(m.instance || "")
            && Math.min(dh, 360 - dh) <= 6
            && Math.abs(Number(f.width || 0) - Number(m.width || 0)) <= 0.1 * Number(f.width || 1))
          g = groups[k]
      }
      if (g) g.ids.push(String(m.id))
      else groups.push({ mob: m, ids: [String(m.id)] })
    }
    return groups
  }

  function removeMob(ids, action) {
    if (busyName !== "") return
    runAction([action || "mob-remove"].concat(ids), ids[0])
  }

  // How far (metres) parsec-guard may run after the Gamekeeper; it reads the
  // value every few seconds, so no restart.
  function setRange(inst, metres) {
    if (busyName !== "") return
    runAction(["set", inst.name, "range=" + Math.round(metres)], inst.name)
  }

  // Read by parsec-guard every few seconds, so no restart.
  function toggleSound(inst) {
    if (busyName !== "") return
    runAction(["set", inst.name, "sound=" + (inst.sound === false ? "1" : "0")], inst.name)
  }

  function editList() {
    root.close()
    Quickshell.execDetached([root.panelScript, "edit"])
  }

  // ------------------------------------------------------- list editing ---
  function openEditor(name) {
    root.close()
    editing = name
  }

  function commitEdit(original, name, label, workspace, peer, macro, nested, nativeGame, win, exe) {
    // A native entry keeps no Parsec fields.
    var fields = ["label=" + label, "workspace=" + workspace, "peer_id=" + (nativeGame ? "" : peer), "macro=" + macro,
                  "nested=" + (nested ? "1" : "0"), "native=" + (nativeGame ? "1" : "0"), "win=" + (nativeGame && !nested ? win : ""),
                  "exe=" + (nativeGame ? exe : "")]
    if (original === "") runAction(["add", "name=" + name].concat(fields), name)
    else runAction(["set", original].concat(fields), original)
    editing = ""
  }

  function removeInstance(name) {
    runAction(["remove", name], name)
    editing = ""
  }

  visible: installed
  implicitWidth: installed ? button.implicitWidth : 0
  implicitHeight: installed ? button.implicitHeight : 0

  Process {
    id: statusProc
    command: [root.panelScript]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.updateInfo(text) }
  }

  Process {
    id: actionProc
    onExited: {
      root.busyName = ""
      root.refresh()
    }
  }

  MacroEditorWindow {
    anchorItem: button
    open: root.editingMacro !== ""
    macro: root.editingMacro === "+" ? ({}) : root.macroDef(root.editingMacro)
    usedBy: root.editingMacro === "+" ? [] : root.macroUsers(root.editingMacro)
    busy: root.busyName !== ""
    fontFamily: root.fontFamily
    foreground: root.barForeground
    onDismissed: root.editingMacro = ""
    onSaved: function (name, json) {
      root.editingMacro = ""
      root.runAction(["macro-save", name, json], name)
    }
    onRemoved: function (name) {
      root.editingMacro = ""
      root.runAction(["macro-remove", name], name)
    }
  }

  InstanceEditorWindow {
    anchorItem: button
    open: root.editing !== ""
    entry: root.editing === "+" ? ({}) : root.entryFor(root.editing)
    macros: root.macros
    busy: root.busyName !== ""
    fontFamily: root.fontFamily
    foreground: root.barForeground
    onDismissed: root.editing = ""
    onSaved: function (original, name, label, workspace, peer, macro, nested, nativeGame, win, exe) {
      root.commitEdit(original, name, label, workspace, peer, macro, nested, nativeGame, win, exe)
    }
    onRemoved: function (name) { root.removeInstance(name) }
  }

  // Background poll while closed; a quicker one while the panel is open so
  // "connected" flips show up promptly.
  Timer {
    interval: Math.max(2, root.setting("interval", 5)) * 1000
    running: !root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    interval: 2000
    running: root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  // ------------------------------------------------------------------ bar ---
  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.showCount && root.connectedCount > 0 ? "󰢹 " + root.connectedCount : "󰢹"
    opacity: root.runningCount > 0 ? 1 : 0.5
    slotSize: root.showCount && root.connectedCount > 0 ? -1 : Style.bar.statusSlot
    tooltipText: ""
    onPressed: function(b) {
      if (b === Qt.MiddleButton) root.refresh()
      else root.toggle()
    }
  }

  // ---------------------------------------------------------------- panel ---
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened && root.installed
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(540))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.confirmingUpdate) root.confirmingUpdate = false
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: scroller
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: column
          width: scroller.width
          spacing: Style.space(14)

          PanelHero {
            width: parent.width
            title: strings.t("title")
            meta: root.statusText
            foreground: root.barForeground
            fontFamily: root.fontFamily
            iconOpacity: root.runningCount > 0 ? 1.0 : 0.5
            iconComponent: Component {
              Text {
                text: "󰢹"
                color: root.barForeground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }
            trailingControl: Component {
              Row {
                spacing: Style.space(4)
                Button {
                  iconText: "󰐕"
                  text: strings.t("action.add")
                  fontSize: Style.font.caption
                  bordered: true
                  foreground: root.barForeground
                  fontFamily: root.fontFamily
                  onClicked: root.openEditor("+")
                }
                Button {
                  iconText: "󰏫"
                  tooltipText: strings.t("action.edit")
                  fontSize: Style.font.caption
                  bordered: true
                  foreground: root.barForeground
                  fontFamily: root.fontFamily
                  onClicked: root.editList()
                }
                Button {
                  iconText: "󰚰"
                  text: root.updateBehind > 0 ? String(root.updateBehind) : ""
                  tooltipText: root.updating ? strings.t("update.running")
                    : root.updateBehind > 0 ? strings.t("update.waiting").arg(root.updateBehind)
                    : strings.t("update.tip")
                  iconSpinning: root.updating
                  active: root.updateBehind > 0
                  fontSize: Style.font.caption
                  bordered: true
                  foreground: root.barForeground
                  fontFamily: root.fontFamily
                  onClicked: if (!root.updating) root.confirmingUpdate = true
                }
              }
            }
          }

          PanelSeparator {
            visible: root.instances.length > 0
            foreground: root.barForeground
          }

          Repeater {
            model: root.instances
            InstanceRow {
              required property var modelData
              width: parent.width
              inst: modelData
            }
          }

          PanelSeparator {
            visible: root.instances.length > 0
            foreground: root.barForeground
          }

          // The macros, each with its steps a click away.
          Item {
            width: parent.width
            height: Math.max(macrosHead.implicitHeight, newMacro.implicitHeight)
            Text {
              id: macrosHead
              anchors.left: parent.left
              anchors.verticalCenter: newMacro.verticalCenter
              textFormat: Text.PlainText
              text: strings.t("macros.title")
              color: root.barForeground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            Button {
              id: newMacro
              anchors.right: parent.right
              iconText: "󰐕"
              text: strings.t("macros.new")
              fontSize: Style.font.caption
              bordered: true
              foreground: root.barForeground
              fontFamily: root.fontFamily
              onClicked: root.editingMacro = "+"
            }
          }

          Repeater {
            model: root.macroDefs
            Item {
              required property var modelData
              width: parent.width
              implicitHeight: Math.max(macroText.implicitHeight, editMacro.implicitHeight)
              opacity: root.busyName === String(modelData.name) ? 0.5 : 1
              Column {
                id: macroText
                anchors.left: parent.left
                anchors.right: editMacro.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                Text {
                  width: parent.width
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: String(modelData.name)
                  color: root.barForeground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }
                Text {
                  width: parent.width
                  elide: Text.ElideRight
                  textFormat: Text.PlainText
                  text: {
                    var users = root.macroUsers(String(modelData.name))
                    return strings.t("macros.detail").arg(Commons.I18n.formatNumber(root.stepCount(modelData)))
                      + (users.length ? "  ·  " + users.join(", ") : "")
                  }
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
              Button {
                id: editMacro
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰏫"
                text: strings.t("macros.edit")
                fontSize: Style.font.caption
                bordered: true
                enabled: root.busyName === ""
                foreground: root.barForeground
                fontFamily: root.fontFamily
                onClicked: root.editingMacro = String(modelData.name)
              }
            }
          }

          PanelSeparator {
            foreground: root.barForeground
          }

          Text {
            visible: root.instances.length > 0
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("mobs.title")
            color: root.barForeground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Repeater {
            model: root.mobGroups
            MobRow {
              required property var modelData
              width: parent.width
              mob: modelData.mob
              ids: modelData.ids
            }
          }

          Text {
            visible: root.instances.length > 0 && root.mobs.length === 0
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("mobs.empty")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          PanelSeparator {
            visible: root.instances.length > 0
            foreground: root.barForeground
          }

          Text {
            visible: root.instances.length > 0
            width: parent.width
            textFormat: Text.PlainText
            text: strings.t("leaders.title")
            color: root.barForeground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Repeater {
            model: root.leaders
            MobRow {
              required property var modelData
              width: parent.width
              mob: modelData
              ids: [String(modelData.id)]
              removeAction: "leader-remove"
            }
          }

          Text {
            visible: root.instances.length > 0 && root.leaders.length === 0
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("leaders.empty")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            visible: root.instances.length === 0
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("hint.emptyAdd")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            visible: root.instances.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: strings.t("hint.login")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      ConfirmDialog {
        anchors.fill: parent
        z: 10
        opened: root.confirmingUpdate
        message: strings.t("update.confirm")
        confirmText: strings.t("update.confirmYes")
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onCanceled: root.confirmingUpdate = false
        onConfirmed: root.runUpdate()
      }
    }
  }

  // One taught mob: thumbnail (the name over the mob) · facts · forget.
  component MobRow: Item {
    id: mobRow
    property var mob: ({})
    property var ids: []
    property string removeAction: "mob-remove"
    readonly property var colour: mob.colour || [200, 200, 200]

    implicitHeight: Math.max(thumb.height, facts.implicitHeight, forget.implicitHeight) + Style.space(4)
    opacity: root.busyName === String(mob.id) ? 0.5 : 1

    Image {
      id: thumb
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      // The whole picture: the name at its top, the mob under it.
      width: Style.space(84)
      height: Style.space(72)
      fillMode: Image.PreserveAspectFit
      source: mob.thumb ? "file://" + mob.thumb : ""
      cache: false
    }

    Rectangle {
      id: swatch
      anchors.left: thumb.right
      anchors.leftMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(10)
      height: width
      radius: width / 2
      color: Qt.rgba(mobRow.colour[0] / 255, mobRow.colour[1] / 255, mobRow.colour[2] / 255, 1)
    }

    Column {
      id: facts
      anchors.left: swatch.right
      anchors.leftMargin: Style.space(8)
      anchors.right: forget.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: 0

      Text {
        width: parent.width
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: String(mobRow.mob.id || "") + (mobRow.ids.length > 1 ? "  ×" + mobRow.ids.length : "")
        color: root.barForeground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        width: parent.width
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: strings.t("mobs.detailFor")
          .arg(String(mobRow.mob.instance || "?"))
          .arg(Commons.I18n.formatNumber(Math.round(Number(mobRow.mob.width || 0))))
          .arg(Commons.I18n.formatNumber(Math.round(Number(mobRow.mob.near || 0))))
          .arg(String(mobRow.mob.taught || ""))
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Button {
      id: forget
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      iconText: "󰆴"
      text: strings.t("mobs.remove")
      fontSize: Style.font.caption
      bordered: true
      enabled: root.busyName === ""
      foreground: root.dim
      fontFamily: root.fontFamily
      onClicked: root.removeMob(mobRow.ids.length ? mobRow.ids : [String(mobRow.mob.id)], mobRow.removeAction)
    }
  }

  // One instance line: status dot · label + details · actions.
  component InstanceRow: Item {
    id: row
    property var inst: ({})

    readonly property bool running: inst.running === true
    readonly property bool connected: inst.connected === true
    // A game on Linux itself. On the desktop there is only its window, nothing
    // to launch or stop; with an X server of its own it is run from here.
    readonly property bool isNative: inst.native === true
    readonly property bool onDesktop: isNative && !inst.display
    readonly property bool canGuard: running && (inst.nested === true || onDesktop)
    readonly property bool rowBusy: root.busyName === inst.name
    readonly property string detail: {
      var parts = []
      var ws = inst.winWorkspace !== null && inst.winWorkspace !== undefined ? inst.winWorkspace : inst.workspace
      if (ws !== null && ws !== undefined) parts.push(strings.t("row.workspace").arg(Commons.I18n.formatNumber(ws)))
      if (inst.display) parts.push(strings.t("row.display").arg(String(inst.display)))
      if (isNative && inst.win) parts.push(strings.t("row.win").arg(String(inst.win)))
      if (inst.spot && inst.spot.length === 2) parts.push(strings.t("row.spot").arg(String(inst.spot[0])).arg(String(inst.spot[1])))
      if (onDesktop) parts.push(running ? strings.t("row.native") : strings.t("row.nativeMissing"))
      else if (isNative) parts.push(running ? strings.t("row.nativeOwn") : strings.t("row.nativeOff"))
      else if (connected) parts.push(strings.t("row.connected").arg(String(inst.host || "")))
      else if (running) parts.push(strings.t("row.idle"))
      else if (!inst.loggedIn) parts.push(strings.t("row.notLoggedIn"))
      if (macroState === "running") parts.push(strings.t("row.macroRunning").arg(String(inst.macro)))
      else if (macroState === "waiting") parts.push(strings.t("row.macroWaiting").arg(String(inst.macro)))
      else if (macroState === "missing") parts.push(strings.t("row.macroMissing").arg(String(inst.macro)))
      return parts.join("  ·  ")
    }
    readonly property string macroState: String(inst.macroState || "")
    readonly property bool macroOn: macroState === "running" || macroState === "waiting"
    readonly property bool hasMacro: running && macroState !== "" && macroState !== "missing"
    readonly property string guardMode: String(inst.guardMode || "")
    readonly property int kills: Number(inst.kills || 0)
    readonly property var deaths: inst.deaths || []
    readonly property var causes: inst.causes || []
    readonly property var live: inst.live || null
    // The last deaths, newest first, each with a guess at what killed it.
    readonly property string deathsText: {
      if (deaths.length === 0) return "--:--"
      var icons = { player: "󰀄", keeper: "󰓾", mimic: "󰜦" }
      var out = []
      for (var i = deaths.length - 1; i >= Math.max(0, deaths.length - 3); i--)
        out.push(String(deaths[i]) + (icons[causes[i]] ? " " + icons[causes[i]] : ""))
      return out.join("  ")
    }
    readonly property string liveText: {
      if (!live) return ""
      if (Number(live.posLost || 0) > 0) return strings.t("live.posLost").arg(Commons.I18n.formatNumber(Number(live.posLost)))
      return strings.t("live." + String(live.doing || "idle")) + "  ·  " + strings.t("live.fps").arg(Commons.I18n.formatNumber(Number(live.fps || 0)))
    }

    // The name line with all its buttons, icons only (what each does is in its
    // tooltip); below it the range slider across the full width.
    readonly property real topHeight: Math.max(nameCol.implicitHeight, actions.implicitHeight) + Style.space(4)
    implicitHeight: topHeight + (rangeRow.visible ? rangeRow.implicitHeight + Style.space(4) : 0)
    opacity: rowBusy ? 0.5 : 1

    Rectangle {
      id: statusDot
      width: Style.space(8)
      height: width
      radius: width / 2
      anchors.left: parent.left
      y: (row.topHeight - height) / 2
      color: row.connected ? root.barForeground : "transparent"
      border.width: row.connected ? 0 : 1
      border.color: row.running ? root.barForeground : root.faint
    }

    Column {
      id: nameCol
      anchors.left: statusDot.right
      anchors.leftMargin: Style.space(10)
      anchors.right: actions.left
      anchors.rightMargin: Style.space(8)
      y: (row.topHeight - height) / 2
      spacing: 0

      Item {
        width: parent.width
        height: nameText.implicitHeight
        clip: true

        Text {
          id: nameText
          anchors.left: parent.left
          width: Math.min(implicitWidth, parent.width - statsRow.implicitWidth - Style.space(8))
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: String(row.inst.label || row.inst.name || "")
          color: root.barForeground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        // Gamekeepers killed and the times of the last deaths since the macro
        // was started at this spot: parsec-guard counts them.
        Row {
          id: statsRow
          anchors.left: nameText.right
          anchors.leftMargin: Style.space(8)
          anchors.verticalCenter: nameText.verticalCenter
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: "󰞇 " + Commons.I18n.formatNumber(row.kills)
            color: root.barForeground
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Text {
            textFormat: Text.PlainText
            text: "† " + row.deathsText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }
      }

      Text {
        width: parent.width
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: row.detail
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      // What its guard is doing right now; red while it cannot read where it is.
      Text {
        visible: row.liveText !== ""
        width: parent.width
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: row.liveText
        color: row.live && Number(row.live.posLost || 0) > 0 ? "#e06c75" : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Row {
      id: rangeRow
      visible: !!row.inst.display || row.onDesktop
      anchors.left: nameCol.left
      anchors.right: parent.right
      y: row.topHeight
      spacing: Style.space(6)

      Text {
        id: rangeLabel
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: strings.t("row.range")
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      PanelSlider {
        id: rangeSlider
        bar: root.bar
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Style.space(60), parent.width - rangeLabel.width - rangeValue.width - 2 * parent.spacing)
        minimum: 0
        maximum: 40
        step: 1
        integer: true
        value: Number(row.inst.range !== undefined ? row.inst.range : 15)
        enabled: root.busyName === ""
        onReleased: function (v) { root.setRange(row.inst, v) }
      }

      Text {
        id: rangeValue
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: strings.t("row.rangeValue").arg(Commons.I18n.formatNumber(Math.round(rangeSlider.liveValue)))
        color: root.barForeground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    Row {
      id: actions
      anchors.right: parent.right
      y: (row.topHeight - height) / 2
      spacing: Style.space(4)

      Button {
        iconText: "󰏫"
        tooltipText: strings.t("action.editInstance")
        fontSize: Style.font.caption
        bordered: true
        enabled: root.busyName === ""
        foreground: root.dim
        fontFamily: root.fontFamily
        onClicked: root.openEditor(row.inst.name)
      }

      Button {
        visible: row.canGuard
        iconText: "󰈈"
        // The detail line is cut off on a crowded row; the last sighting goes
        // here instead.
        tooltipText: row.guardMode === "spot" && row.inst.guardSeen ? strings.t("action.guardSeen").arg(String(row.inst.guardSeen)) : strings.t("action.guardTip")
        fontSize: Style.font.caption
        bordered: true
        active: row.guardMode === "spot"
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.toggleGuard(row.inst, "spot")
      }

      Button {
        visible: row.canGuard
        iconText: "󰓥"
        tooltipText: strings.t("action.levelTip")
        fontSize: Style.font.caption
        bordered: true
        active: row.guardMode === "level"
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.toggleGuard(row.inst, "level")
      }

      Button {
        visible: row.canGuard
        iconText: "󰖃"
        tooltipText: strings.t("action.followTip")
        fontSize: Style.font.caption
        bordered: true
        active: row.guardMode === "follow"
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.toggleGuard(row.inst, "follow")
      }

      Button {
        visible: row.canGuard
        iconText: "󰆣"
        tooltipText: strings.t("action.teachTip")
        fontSize: Style.font.caption
        bordered: true
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.teachMob(row.inst)
      }

      Button {
        visible: row.canGuard
        iconText: row.inst.sound === false ? "󰖁" : "󰕾"
        tooltipText: row.inst.sound === false ? strings.t("action.soundOff") : strings.t("action.soundOn")
        fontSize: Style.font.caption
        bordered: true
        active: row.inst.sound !== false
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.toggleSound(row.inst)
      }

      Button {
        visible: row.hasMacro
        iconText: "󰌌"
        tooltipText: row.macroOn ? strings.t("action.macroStop") : strings.t("action.macro")
        fontSize: Style.font.caption
        bordered: true
        active: row.macroOn
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.toggleMacro(row.inst)
      }

      Button {
        visible: row.running
        iconText: "󰍹"
        tooltipText: strings.t("action.show")
        fontSize: Style.font.caption
        bordered: true
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.focusInstance(row.inst)
      }

      Button {
        visible: row.running && !row.onDesktop
        iconText: "󰓛"
        tooltipText: strings.t("action.stop")
        fontSize: Style.font.caption
        bordered: true
        enabled: !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.stopInstance(row.inst)
      }

      Button {
        visible: !row.running && !row.onDesktop
        iconText: "󰐊"
        tooltipText: row.inst.peer_id ? strings.t("action.connect") : strings.t("action.launch")
        fontSize: Style.font.caption
        bordered: true
        enabled: (root.hasBwrap || row.isNative) && !row.rowBusy && root.busyName === ""
        foreground: root.barForeground
        fontFamily: root.fontFamily
        onClicked: root.launch(row.inst)
      }
    }
  }
}
