import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ThreadView.js" as ThreadView
import "RowMenu.js" as RowMenu

// An email thread read in the panel (left click or Enter on a row), so a short
// exchange needs no trip to the terminal app. Oldest message first; a long thread opens with
// its last two messages open and scrolled to the newest. The earlier messages a reply quotes
// are folded away. Links open in the browser; nothing is loaded from the email itself (no
// remote images). The card (RowMenuCard.qml) owns the keys; it calls scrollBy and friends.
Item {
  id: root

  property var actions: null
  property color foreground: Commons.Color.foreground
  property color dim: Qt.darker(foreground, 1.55)
  property color urgent: Commons.Color.urgent
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  // The most height the card can give: the thread scrolls inside it.
  property real maxHeight: Style.space(520)

  property var item: null
  property string tab: ""
  // The card's ask-twice state: Screen out reads "Sure? Screen out".
  property bool armed: false
  property var messages: []
  property bool loading: false
  property string error: ""
  // Per message id: true = open, absent = as startsOpen says; quoted parts shown.
  property var openState: ({})
  property var historyShown: ({})
  property bool _scrollToNewest: false
  // False while the row menu sits under the thread (More…): the menu takes their place.
  property bool showButtons: true
  // The link under the pointer, shown at the bottom as a browser does: where a click goes.
  property string hoveredUrl: ""
  property int _request: 0

  signal linkRequested(string url)
  signal actionRequested(var action)
  // Keys pressed while a message's text has the focus (it keeps Ctrl+C and Ctrl+A).
  signal keyForwarded(var event)
  // A message's text took the focus (a click to select some of it).
  signal textFocused()

  implicitHeight: Math.min(maxHeight, Math.max(Style.space(120), flick.contentHeight)
    + (showButtons ? footer.implicitHeight + Style.space(8) : 0))

  // Signed out: nothing of the thread stays behind.
  function forget() {
    _request++
    item = null
    messages = []
    openState = ({})
    historyShown = ({})
    hoveredUrl = ""
    error = ""
    loading = false
  }

  function start(target) {
    var same = item && target && String(item.topicId) === String(target.topicId)
    item = target
    hoveredUrl = ""
    if (!same) {
      openState = ({})
      historyShown = ({})
      var cached = actions ? actions.cachedThread(target) : null
      messages = cached ? cached.messages : []
      error = ""
      _scrollToNewest = true
      flick.contentY = 0
      if (cached) Qt.callLater(scrollToNewest)
    }
    load()
  }

  function load() {
    if (!actions || !item) return
    var request = ++_request
    loading = messages.length === 0
    actions.readThread(item, function(result) {
      if (request !== _request) return
      loading = false
      if (!result.ok) {
        if (messages.length === 0) error = result.error
        return
      }
      error = ""
      var grew = result.messages.length !== messages.length
      messages = result.messages
      if (grew) {
        _scrollToNewest = true
        Qt.callLater(scrollToNewest)
      }
    })
  }

  function isOpen(message, index) {
    var state = openState[message.id]
    return state === undefined ? ThreadView.startsOpen(index, messages.length) : state === true
  }

  function setOpen(message, value) {
    var next = {}
    for (var k in openState) next[k] = openState[k]
    next[message.id] = value
    openState = next
  }

  function toggleHistory(message) {
    var next = {}
    for (var k in historyShown) next[k] = historyShown[k]
    next[message.id] = !historyShown[message.id]
    historyShown = next
  }

  function expandAll() {
    var next = {}
    var allOpen = true
    for (var i = 0; i < messages.length; i++) if (!isOpen(messages[i], i)) allOpen = false
    for (var j = 0; j < messages.length; j++) next[messages[j].id] = !allOpen || j === messages.length - 1
    openState = next
  }

  function scrollToNewest() {
    if (!_scrollToNewest || messageColumn.children.length === 0) return
    var last = null
    for (var i = messageColumn.children.length - 1; i >= 0 && last === null; i--) {
      if (messageColumn.children[i].isMessage) last = messageColumn.children[i]
    }
    if (!last) return
    // The column places its messages later than they are made: ask it now.
    messageColumn.forceLayout()
    if (last.y <= 0 && messages.length > 1) return
    _scrollToNewest = false
    var maxY = Math.max(0, flick.contentHeight - flick.height)
    flick.contentY = Math.min(maxY, Math.max(0, last.y - Style.space(4)))
  }

  function scrollBy(pixels) {
    var maxY = Math.max(0, flick.contentHeight - flick.height)
    flick.contentY = Math.max(0, Math.min(maxY, flick.contentY + pixels))
  }
  function page(direction) { scrollBy(direction * Math.max(Style.space(40), flick.height - Style.space(36))) }
  function toTop() { flick.contentY = 0 }
  function toBottom() { flick.contentY = Math.max(0, flick.contentHeight - flick.height) }

  function recipientsLine(message) {
    var names = message.to.concat(message.cc)
    if (names.length === 0) return ""
    var shown = names.slice(0, 3).join(", ")
    return "to " + shown + (names.length > 3 ? " +" + (names.length - 3) : "")
  }

  readonly property var colors: ({ link: String(accent), dim: String(dim) })

  Flickable {
    id: flick
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: root.showButtons ? footer.top : parent.bottom
    anchors.bottomMargin: Style.space(6)
    contentWidth: width
    contentHeight: messageColumn.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
    onContentHeightChanged: if (root._scrollToNewest) Qt.callLater(root.scrollToNewest)

    Column {
      id: messageColumn
      width: flick.width - Style.space(8)
      spacing: Style.space(4)

      Text {
        visible: root.loading || root.error !== ""
        width: parent.width
        text: root.loading ? "Reading the thread…" : root.error + " · T opens it in the terminal app"
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: root.error !== "" ? root.urgent : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }

      Repeater {
        model: root.messages

        Column {
          id: message
          required property var modelData
          required property int index
          readonly property bool isMessage: true
          readonly property bool open: root.isOpen(modelData, index)
          readonly property var parts: ThreadView.splitHistory(modelData.body)
          readonly property bool showHistory: root.historyShown[modelData.id] === true
          width: messageColumn.width
          spacing: Style.space(3)

          Rectangle {
            visible: message.index > 0
            width: parent.width
            height: 1
            color: Qt.alpha(root.foreground, 0.14)
          }

          Item {
            width: parent.width
            implicitHeight: headerColumn.implicitHeight + Style.space(4)

            Column {
              id: headerColumn
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.topMargin: Style.space(3)
              spacing: Style.space(1)

              Item {
                width: parent.width
                implicitHeight: fromText.implicitHeight

                Text {
                  id: fromText
                  anchors.left: parent.left
                  anchors.right: timeText.left
                  anchors.rightMargin: Style.space(8)
                  text: message.modelData.from || message.modelData.fromEmail
                  textFormat: Text.PlainText
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  elide: Text.ElideRight
                }

                Text {
                  id: timeText
                  anchors.right: parent.right
                  anchors.verticalCenter: fromText.verticalCenter
                  text: ThreadView.messageTime(message.modelData.at, Date.now())
                  textFormat: Text.PlainText
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }

              Text {
                width: parent.width
                visible: text !== ""
                text: message.open ? root.recipientsLine(message.modelData) : message.modelData.summary
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.setOpen(message.modelData, !message.open)
            }
          }

          TextEdit {
            id: bodyText
            visible: message.open
            width: parent.width
            readOnly: true
            selectByMouse: true
            textFormat: TextEdit.RichText
            wrapMode: TextEdit.Wrap
            text: message.open ? ThreadView.toRichText(message.parts.text, root.colors) : ""
            color: root.foreground
            selectionColor: Qt.alpha(root.accent, 0.4)
            selectedTextColor: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            onLinkActivated: function(link) { root.linkRequested(link) }
            onLinkHovered: function(link) { root.hoveredUrl = link }
            onActiveFocusChanged: if (activeFocus) root.textFocused()
            Keys.onPressed: function(event) {
              var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
              if (ctrl && (event.key === Qt.Key_C || event.key === Qt.Key_A)) return
              root.keyForwarded(event)
              event.accepted = true
            }

            HoverHandler {
              cursorShape: bodyText.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
              onHoveredChanged: if (!hovered) root.hoveredUrl = ""
            }
          }

          Text {
            visible: message.open && message.parts.history !== ""
            text: message.showHistory ? "Hide quoted text" : "··· quoted text"
            textFormat: Text.PlainText
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption

            MouseArea {
              anchors.fill: parent
              anchors.margins: -Style.space(3)
              cursorShape: Qt.PointingHandCursor
              onClicked: root.toggleHistory(message.modelData)
            }
          }

          TextEdit {
            visible: message.open && message.showHistory
            width: parent.width
            readOnly: true
            selectByMouse: true
            textFormat: TextEdit.RichText
            wrapMode: TextEdit.Wrap
            text: visible ? ThreadView.toRichText(message.parts.history, root.colors) : ""
            color: root.dim
            selectionColor: Qt.alpha(root.accent, 0.4)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            onLinkActivated: function(link) { root.linkRequested(link) }
            onLinkHovered: function(link) { root.hoveredUrl = link }
            onActiveFocusChanged: if (activeFocus) root.textFocused()
            Keys.onPressed: function(event) {
              var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
              if (ctrl && (event.key === Qt.Key_C || event.key === Qt.Key_A)) return
              root.keyForwarded(event)
              event.accepted = true
            }

            HoverHandler {
              cursorShape: parent.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
              onHoveredChanged: if (!hovered) root.hoveredUrl = ""
            }
          }

          Item { width: 1; height: Style.space(2) }
        }
      }
    }
  }

  Rectangle {
    id: linkPreview
    visible: root.hoveredUrl !== ""
    anchors.left: flick.left
    anchors.bottom: flick.bottom
    width: Math.min(flick.width, linkPreviewText.implicitWidth + Style.space(12))
    height: linkPreviewText.implicitHeight + Style.space(4)
    radius: Style.space(4)
    color: Commons.Color.popups.background
    border.color: Qt.alpha(root.foreground, 0.28)
    border.width: Math.max(1, Style.normalBorderWidth)

    Text {
      id: linkPreviewText
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      text: root.hoveredUrl
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideMiddle
    }
  }

  Column {
    id: footer
    visible: root.showButtons
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    spacing: Style.space(4)

    Flow {
      width: parent.width
      spacing: Style.space(4)

      Repeater {
        model: RowMenu.readerButtons(root.tab)

        Button {
          required property var modelData
          readonly property bool isArmed: modelData.action.kind === "screenOut" && root.armed
          text: isArmed ? "Sure? Screen out" : (modelData.checked ? "✓ " : "") + modelData.label
          selected: modelData.checked === true || isArmed
          foreground: modelData.danger ? root.urgent : root.foreground
          background: "transparent"
          accent: isArmed ? root.urgent : root.accent
          bordered: true
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          horizontalPadding: Style.space(7)
          verticalPadding: Style.space(2)
          tooltipText: modelData.tip
          onClicked: root.actionRequested(modelData.action)
        }
      }
    }

    Text {
      width: parent.width
      text: root.tab === "screener" ? "Screen them in to a box, or out · J K scroll · Esc back"
        : root.tab === "search" ? "⇧R reply · F forward · J K scroll · A open all · Esc back"
        : "⇧R reply · J K scroll · A open all · T terminal · Esc back"
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }
}
