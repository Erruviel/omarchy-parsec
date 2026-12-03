import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A macro's steps, played by parsec-guard into the instance's own X server:
// hold or let go of a button, click one, press a key so many times, wait.
// Each step comes so many milliseconds after the one before; the whole list
// loops, so many times or for ever. The same screen-centred overlay as the
// instance editor.
PanelWindow {
  id: root

  required property Item anchorItem
  property bool open: false
  // The macro being edited ({name, events, repeat}); one without a name is new.
  property var macro: ({})
  property var usedBy: []
  property string fontFamily: Style.font.family
  property color foreground: Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property color urgent: Color.urgent
  property bool busy: false

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  readonly property bool adding: !macro || !macro.name
  // The steps being edited. Typing changes them in place (a new array would
  // rebuild the rows and take the cursor out of the field); adding, removing,
  // moving and a new kind of step replace the array.
  property var steps: []
  property string pendingCount: "0"
  property string pendingInterval: "0"

  signal saved(string name, string json)
  signal removed(string name)
  signal dismissed()

  // Which macro the steps were taken from ("+" a new one): seeded again when
  // that changes, as when the panel's status comes after the window opened.
  property string seeded: ""
  function trySeed() {
    if (!open) return
    var key = adding ? "+" : String(macro.name)
    if (seeded === key) return
    seed()
    seeded = key
  }
  function seed() {
    var src = (macro && macro.events) || []
    var out = []
    for (var i = 0; i < src.length; i++) out.push(Object.assign({}, src[i]))
    steps = out
    var rep = (macro && macro.repeat) || {}
    pendingCount = String(rep.count || 0)
    pendingInterval = String(rep.intervalMs || 0)
    nameField.text = adding ? "" : String(macro.name)
  }
  onOpenChanged: {
    if (open) {
      trySeed()
      Qt.callLater(function () { if (root.open && root.adding) nameField.forceActiveFocus() })
    } else {
      seeded = ""
    }
  }
  onMacroChanged: trySeed()
  Component.onCompleted: trySeed()

  function number(text, fallback) {
    var n = parseInt(String(text).trim(), 10)
    return isNaN(n) || n < 0 ? fallback : n
  }
  function setKind(i, kind) {
    var s = steps.slice()
    var old = s[i]
    var step = { type: kind, delayMs: old.delayMs || 0 }
    if (kind === "key") step.key = old.key || "e"
    else if (kind !== "wait") step.button = old.button || "left"
    if (old.times > 1 && (kind === "key" || kind === "click")) step.times = old.times
    s[i] = step
    steps = s
  }
  function addStep() {
    var s = steps.slice()
    s.push({ type: "key", key: "e", delayMs: 20 })
    steps = s
  }
  function removeStep(i) {
    var s = steps.slice()
    s.splice(i, 1)
    steps = s
  }
  function moveStep(i, by) {
    var j = i + by
    if (j < 0 || j >= steps.length) return
    var s = steps.slice()
    var t = s[i]; s[i] = s[j]; s[j] = t
    steps = s
  }
  function commit() {
    var events = []
    for (var i = 0; i < steps.length; i++) {
      var st = Object.assign({}, steps[i])
      st.delayMs = number(st.delayMs, 0)
      if (st.times !== undefined) {
        st.times = number(st.times, 1)
        if (st.times <= 1) delete st.times
      }
      events.push(st)
    }
    var name = adding ? nameField.text.trim() : String(macro.name)
    saved(name, JSON.stringify({ events: events, repeat: { count: number(pendingCount, 0), intervalMs: number(pendingInterval, 0) } }))
  }

  readonly property var kindOptions: [
    { value: "buttonDown", label: strings.t("macro.buttonDown") },
    { value: "buttonUp", label: strings.t("macro.buttonUp") },
    { value: "click", label: strings.t("macro.click") },
    { value: "key", label: strings.t("macro.key") },
    { value: "wait", label: strings.t("macro.wait") }
  ]
  readonly property var buttonOptions: [
    { value: "left", label: strings.t("macro.left") },
    { value: "right", label: strings.t("macro.right") },
    { value: "middle", label: strings.t("macro.middle") }
  ]

  visible: open
  screen: anchorItem && anchorItem.QsWindow.window ? anchorItem.QsWindow.window.screen : null
  anchors { top: true; bottom: true; left: true; right: true }
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "erruviel-parsec-macro-editor"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

  Item {
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: root.dismissed()

    Rectangle {
      anchors.fill: parent
      color: Util.alpha(Color.background, 0.72)
      MouseArea { anchors.fill: parent; onClicked: root.dismissed() }
    }

    BorderSurface {
      id: card
      width: Math.min(parent.width - Style.space(48), Style.space(620))
      height: Math.min(parent.height - Style.space(48), card.contentTopInset + card.contentBottomInset + column.implicitHeight)
      anchors.centerIn: parent
      color: Color.popups.background
      borderSpec: Border.flat(Color.accent, Style.normalBorderWidth)
      padding: Style.space(20)
      radius: Style.cornerRadius

      MouseArea { anchors.fill: parent; onClicked: {} }

      Flickable {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        anchors.rightMargin: card.contentRightInset
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: column
          width: parent.width
          spacing: Style.space(12)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.adding ? strings.t("macro.addTitle") : strings.t("macro.editTitle").arg(String(root.macro.name || ""))
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            elide: Text.ElideMiddle
          }

          Column {
            visible: root.adding
            width: parent.width
            spacing: 3
            Caption { text: strings.t("macro.name") + "  ·  " + strings.t("macro.nameHint") }
            TextField {
              id: nameField
              width: parent.width
              foreground: root.foreground
              font.family: root.fontFamily
            }
          }

          Caption {
            width: parent.width
            wrapMode: Text.WordWrap
            text: strings.t("macro.stepsHint")
          }

          Repeater {
            model: root.steps
            StepRow {
              required property var modelData
              required property int index
              width: column.width
              step: modelData
              at: index
            }
          }

          Button {
            iconText: "󰐕"
            text: strings.t("macro.addStep")
            bordered: true
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.addStep()
          }

          Row {
            width: parent.width
            spacing: Style.space(6)
            readonly property real cell: (width - spacing) / 2

            Column {
              width: parent.cell
              spacing: 3
              Caption { text: strings.t("macro.repeat") }
              TextField {
                width: parent.width
                text: root.pendingCount
                foreground: root.foreground
                font.family: root.fontFamily
                onTextEdited: root.pendingCount = text
              }
            }
            Column {
              width: parent.cell
              spacing: 3
              Caption { text: strings.t("macro.interval") }
              TextField {
                width: parent.width
                text: root.pendingInterval
                foreground: root.foreground
                font.family: root.fontFamily
                onTextEdited: root.pendingInterval = text
              }
            }
          }

          Caption {
            visible: !root.adding && root.usedBy.length > 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: strings.t("macro.usedBy").arg(root.usedBy.join(", "))
          }

          Item {
            width: parent.width
            height: actions.implicitHeight

            Button {
              visible: !root.adding
              anchors.left: parent.left
              iconText: "󰩹"
              text: strings.t("editor.remove")
              tooltipText: root.usedBy.length > 0 ? strings.t("macro.removeBlocked") : ""
              bordered: true
              enabled: root.usedBy.length === 0 && !root.busy
              foreground: root.urgent
              fontFamily: root.fontFamily
              onClicked: root.removed(String(root.macro.name))
            }

            Row {
              id: actions
              anchors.right: parent.right
              spacing: Style.space(8)

              Button {
                text: strings.t("editor.cancel")
                bordered: true
                foreground: root.dim
                fontFamily: root.fontFamily
                onClicked: root.dismissed()
              }

              Button {
                iconText: "󰆓"
                text: strings.t("editor.save")
                bordered: true
                enabled: !root.busy && root.steps.length > 0 && (!root.adding || /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(nameField.text.trim()))
                foreground: root.foreground
                fontFamily: root.fontFamily
                onClicked: root.commit()
              }
            }
          }
        }
      }
    }
  }

  component Caption: Text {
    textFormat: Text.PlainText
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
  }

  // One step: kind · button or key · times · ms after the one before · move, drop.
  component StepRow: Row {
    id: row
    property var step: ({})
    property int at: 0
    readonly property string kind: String(step.type || "wait")
    spacing: Style.space(6)
    height: Math.max(kindBox.implicitHeight, Style.spacing.controlHeight)

    Dropdown {
      id: kindBox
      width: Style.space(150)
      showLabel: false
      value: row.kind
      options: root.kindOptions
      fontFamily: root.fontFamily
      onChanged: function (v) { if (v !== row.kind) root.setKind(row.at, v) }
    }

    Dropdown {
      visible: row.kind === "buttonDown" || row.kind === "buttonUp" || row.kind === "click"
      width: Style.space(110)
      showLabel: false
      value: String(row.step.button || "left")
      options: root.buttonOptions
      fontFamily: root.fontFamily
      onChanged: function (v) { root.steps[row.at].button = v }
    }

    TextField {
      visible: row.kind === "key"
      width: Style.space(110)
      text: String(row.step.key || "")
      placeholderText: "e, 3, f5, ctrl+c"
      foreground: root.foreground
      font.family: root.fontFamily
      onTextEdited: root.steps[row.at].key = text.trim()
    }

    // A step with no button or key, or no count, keeps its place in the
    // columns: the milliseconds stay under each other.
    Item {
      visible: row.kind === "wait"
      width: Style.space(110)
      height: 1
    }

    TextField {
      opacity: row.kind === "key" || row.kind === "click" ? 1 : 0
      enabled: opacity === 1
      width: Style.space(64)
      text: String(row.step.times || 1)
      foreground: root.foreground
      font.family: root.fontFamily
      onTextEdited: root.steps[row.at].times = text
      ToolTip.visible: hovered
      ToolTip.text: strings.t("macro.times")
    }

    TextField {
      width: Style.space(76)
      text: String(row.step.delayMs || 0)
      foreground: root.foreground
      font.family: root.fontFamily
      onTextEdited: root.steps[row.at].delayMs = text
      ToolTip.visible: hovered
      ToolTip.text: strings.t("macro.delay")
    }

    Button {
      iconText: "󰁝"
      tooltipText: strings.t("macro.up")
      enabled: row.at > 0
      foreground: root.dim
      fontFamily: root.fontFamily
      onClicked: root.moveStep(row.at, -1)
    }
    Button {
      iconText: "󰁅"
      tooltipText: strings.t("macro.down")
      enabled: row.at < root.steps.length - 1
      foreground: root.dim
      fontFamily: root.fontFamily
      onClicked: root.moveStep(row.at, 1)
    }
    Button {
      iconText: "󰅖"
      tooltipText: strings.t("macro.drop")
      foreground: root.urgent
      fontFamily: root.fontFamily
      onClicked: root.removeStep(row.at)
    }
  }
}
