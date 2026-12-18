import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "RowMenu.js" as RowMenu

// The typing box in the row menu's place: a reply (shows who it goes to, HEY's own
// dry run), a forward (To, with contacts suggested, and an optional note), a new thread
// name, a note, or a new collection's name. Ctrl+Enter sends a reply, forward or note;
// Enter saves a name. Esc goes back. A reply or forward waits RowActions.sendDelayMs
// before it goes, and Z or UNDO takes it back.
FocusScope {
  id: root

  property var actions: null
  property color foreground: Commons.Color.foreground
  property color dim: Qt.darker(foreground, 1.55)
  property color urgent: Commons.Color.urgent
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family

  property string kind: ""
  property var item: null
  property var envelope: null
  property bool envelopeLoading: false
  property string problem: ""
  property int suggestionIndex: 0

  readonly property bool hasBody: kind === "reply" || kind === "forward" || kind === "note"
  readonly property bool hasLine: kind === "rename" || kind === "newCollection"
  readonly property var suggestions: kind === "forward" && actions && item
    ? RowMenu.contactSuggestions(actions.contactsFor(item.accountId), toField.text, 4) : []

  signal submitted(var extra)
  signal cancelled()

  implicitHeight: column.implicitHeight

  function start(newKind, target, preset) {
    kind = newKind
    item = target
    problem = ""
    envelope = null
    suggestionIndex = 0
    body.text = String(preset.text || "")
    toField.text = String(preset.to || "")
    line.text = newKind === "rename" ? String(preset.text || target.title || "") : String(preset.text || "")
    if (newKind === "reply" && actions) {
      envelopeLoading = true
      var wanted = target
      actions.previewReply(target, function(found) {
        if (root.item !== wanted) return
        root.envelopeLoading = false
        root.envelope = found
      })
    }
    if (newKind === "forward" && actions) actions.loadContacts(target.accountId)
    Qt.callLater(function() {
      if (root.kind === "forward" && toField.text === "") toField.forceActiveFocus()
      else if (root.hasLine) { line.forceActiveFocus(); line.selectAll() }
      else body.forceActiveFocus()
    })
  }

  function heading() {
    if (kind === "reply") return "Reply"
    if (kind === "forward") return "Forward"
    if (kind === "rename") return "Rename thread"
    if (kind === "note") return "Add a note (only people with access to the thread see it)"
    if (kind === "newCollection") return "New collection (this email goes in it)"
    return ""
  }

  function envelopeText() {
    if (envelopeLoading) return "Finding who it goes to…"
    if (!envelope) return "HEY will address it as its web app does."
    var to = envelope.to.concat(envelope.cc).join(", ")
    return "To " + (to || "(nobody found)") + (envelope.from ? "  ·  from " + envelope.from : "")
  }

  function submitLabel() {
    if (kind === "reply") return "Send"
    if (kind === "forward") return "Forward"
    if (kind === "note") return "Add note"
    if (kind === "newCollection") return "Create"
    return "Save"
  }

  function submit() {
    problem = ""
    if (kind === "forward") {
      var to = toField.text.trim()
      if (!RowMenu.plausibleAddress(to)) { problem = "Type an email address in To."; toField.forceActiveFocus(); return }
      submitted({ to: to, text: body.text })
      return
    }
    if (hasBody) {
      if (body.text.trim() === "") { problem = kind === "note" ? "The note is empty." : "The reply is empty."; return }
      submitted({ text: body.text })
      return
    }
    if (line.text.trim() === "") { problem = "Type a name."; return }
    if (kind === "rename" && item && line.text.trim() === item.title) { problem = "That is its name already."; return }
    submitted({ text: line.text })
  }

  function pickSuggestion(index) {
    if (index < 0 || index >= suggestions.length) return
    toField.text = suggestions[index].email
    body.forceActiveFocus()
  }

  // Ctrl+Enter sends from anywhere in the box; Esc goes back.
  Keys.onPressed: function(event) {
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    if (event.key === Qt.Key_Escape) { cancelled(); event.accepted = true; return }
    if (ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) { submit(); event.accepted = true }
  }

  Column {
    id: column
    width: parent.width
    spacing: Style.space(6)

    Text {
      width: parent.width
      text: root.heading()
      textFormat: Text.PlainText
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      wrapMode: Text.Wrap
    }

    Text {
      visible: root.kind === "reply"
      width: parent.width
      text: root.envelopeText()
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
    }

    TextField {
      id: toField
      visible: root.kind === "forward"
      width: parent.width
      placeholderText: "To: name or address"
      foreground: root.foreground
      accent: root.accent
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      onTextChanged: root.suggestionIndex = 0
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Down && root.suggestions.length > 0) {
          root.suggestionIndex = Math.min(root.suggestions.length - 1, root.suggestionIndex + 1); event.accepted = true
        } else if (event.key === Qt.Key_Up && root.suggestions.length > 0) {
          root.suggestionIndex = Math.max(0, root.suggestionIndex - 1); event.accepted = true
        } else if ((event.key === Qt.Key_Tab || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            && !(event.modifiers & Qt.ControlModifier) && root.suggestions.length > 0) {
          root.pickSuggestion(root.suggestionIndex); event.accepted = true
        } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ControlModifier)) {
          body.forceActiveFocus(); event.accepted = true
        }
      }
    }

    Column {
      visible: root.suggestions.length > 0 && toField.activeFocus
      width: parent.width

      Repeater {
        model: root.suggestions

        CursorSurface {
          required property var modelData
          required property int index
          width: parent.width
          implicitHeight: suggestionText.implicitHeight + Style.space(6)
          foreground: root.foreground
          hasCursor: root.suggestionIndex === index

          Text {
            id: suggestionText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.space(7)
            anchors.verticalCenter: parent.verticalCenter
            text: (modelData.name ? modelData.name + "  " : "") + "<" + modelData.email + ">"
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: root.pickSuggestion(index)
          }
        }
      }
    }

    TextField {
      id: line
      visible: root.hasLine
      width: parent.width
      placeholderText: root.kind === "newCollection" ? "Collection name" : "Thread name"
      foreground: root.foreground
      accent: root.accent
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      onAccepted: root.submit()
    }

    Rectangle {
      visible: root.hasBody
      width: parent.width
      height: Math.max(Style.space(66), Math.min(Style.space(160), body.implicitHeight + Style.space(4)))
      color: "transparent"
      border.color: body.activeFocus ? root.accent : Qt.alpha(root.foreground, 0.3)
      border.width: Math.max(1, Style.normalBorderWidth)
      radius: Style.cornerRadius

      ScrollView {
        anchors.fill: parent
        anchors.margins: Style.space(2)

        TextArea {
          id: body
          placeholderText: root.kind === "forward" ? "A note above it (optional)" : root.kind === "note" ? "Note" : "A line or two"
          placeholderTextColor: root.dim
          color: root.foreground
          selectionColor: Qt.alpha(root.accent, 0.4)
          selectedTextColor: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: TextEdit.Wrap
          textFormat: TextEdit.PlainText
          background: null
        }
      }
    }

    Text {
      visible: root.problem !== ""
      width: parent.width
      text: root.problem
      textFormat: Text.PlainText
      color: root.urgent
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
    }

    Item {
      width: parent.width
      implicitHeight: Math.max(hint.implicitHeight, buttons.implicitHeight)

      Text {
        id: hint
        anchors.left: parent.left
        anchors.right: buttons.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        text: root.hasBody
          ? "Ctrl+Enter " + root.submitLabel().toLowerCase() + (root.kind === "note" ? "" : "s (10 s to undo)") + " · Esc back"
          : "Enter " + root.submitLabel().toLowerCase() + "s · Esc back"
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }

      Row {
        id: buttons
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        Button {
          text: "Cancel"
          foreground: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(2)
          onClicked: root.cancelled()
        }

        Button {
          text: root.submitLabel()
          bordered: true
          selected: true
          foreground: root.foreground
          accent: root.accent
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(10)
          verticalPadding: Style.space(2)
          onClicked: root.submit()
        }
      }
    }
  }
}
