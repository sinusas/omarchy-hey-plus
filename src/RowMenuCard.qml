import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "RowMenu.js" as RowMenu

// The row menu, drawn over the email list: a flat list with headings (RowMenu.js
// says what is in it), and in its place the thread reader (ThreadReader.qml), the typing box
// (RowComposer.qml) or the bubble date picker (BubbleDatePicker.qml). Keys: arrows (or j k h l) move, Enter or Space picks, the
// row keys work here too, Esc goes back. It takes the keyboard while open.
FocusScope {
  id: root

  property var actions: null
  property color foreground: Commons.Color.foreground
  property color dim: Qt.darker(foreground, 1.55)
  property color urgent: Commons.Color.urgent
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family

  property var item: null
  property string tab: ""
  // "" (closed), "menu", "read", "date", or a composer kind: reply, forward, rename, note,
  // newCollection
  property string mode: ""
  // Where Esc goes back to: from the box or the picker, "menu" or "read" (the reader); from
  // the menu, "read" when it was opened there.
  property string returnTo: ""
  property string menuFrom: ""
  readonly property bool active: mode !== ""
  // More… from the reader: the thread stays in view, the menu its own panel docked under it.
  readonly property bool menuOverReader: mode === "menu" && menuFrom === "read"
  // Workflows, collections and labels left out of the menu, by name (the panel's
  // settings): { workflows: [...], collections: [...], labels: [...] }.
  property var hiddenMenuItems: ({ workflows: [], collections: [], labels: [] })
  // The typing box is showing (what it holds is not to be replaced).
  readonly property bool composing: active && mode !== "menu" && mode !== "read" && mode !== "date"
  property int cursorEntry: -1
  property int cursorChip: -1
  property bool spamArmed: false
  // Where the reader's ↗ button opens ("app", "tui" or "browser"; the panel's setting).
  property string openButtonAction: "app"
  readonly property string openButtonLabel: openButtonAction === "tui" ? "the HEY terminal app"
    : openButtonAction === "browser" ? "the browser" : "the HEY app"
  // How tall the thread may grow before it scrolls (the panel's room under its header).
  property real readerMaxHeight: Style.space(540)

  readonly property string boxSuffix: tab === "aside" ? " · Set Aside" : tab === "later" ? " · Reply Later"
    : tab === "bubble" ? " · Bubble Up" : tab === "feed" ? " · The Feed" : tab === "trail" ? " · Paper Trail"
    : tab === "screener" ? " · Screener" : tab === "search" ? " · search result" : ""
  readonly property var lookups: actions && item ? actions.lookupsFor(item.accountId) : ({ collections: [], labels: [], workflows: [] })
  // A long collection or label row opened by its "+N more…": section -> true; and what its
  // filter box holds (hides chips, the menu is not rebuilt, so the box keeps the keys).
  property var openedRows: ({})
  property var rowFilters: ({})
  // The filter box being typed in: it has the keys, and gets them back when the menu is
  // made again (opening another row, or lists coming in) while it is in use. Leaving the
  // box, or the menu, lets go of it, so a box left alone doesn't take them back later.
  property string focusFilter: ""
  onModeChanged: if (mode !== "menu") focusFilter = ""
  readonly property var entries: mode === "menu" && item ? RowMenu.menuEntries(item, tab, lookups, menuFrom === "read", hiddenMenuItems, openedRows) : []

  // "open" choices: the panel closes first (Panel.openThenClose).
  signal openRequested(var item, string via)
  signal linkRequested(string url)
  signal closed()
  // Reading here never marks an email seen by itself: the reader's ✓ does (or E, a reply,
  // a move). Back (Esc) leaves it as it was, so a quick look keeps it in New.
  // ✓ in this tab: pop a bubble, else mark seen, or unseen when it already is seen.
  readonly property var seenAction: !item ? null : tab === "bubble" ? { kind: "pop" }
    : item.unread ? { kind: "seen" } : { kind: "unseen" }

  function origin(from) { return from === true ? "menu" : typeof from === "string" ? from : "" }

  visible: active
  implicitHeight: card.implicitHeight
  // Whether the menu has to scroll (for tests).
  readonly property bool menuScrolls: menuFlick.interactive

  function openMenu(target, inTab, section, from) {
    if (!target) return
    item = target
    tab = String(inTab || "")
    spamArmed = false
    if (from !== "keep") { menuFrom = origin(from) === "read" ? "read" : ""; openedRows = ({}); rowFilters = ({}); focusFilter = "" }
    mode = "menu"
    if (actions) actions.loadLookups(target.accountId)
    var stop = RowMenu.firstStopInSection(entries, section || "", rowFilters)
    cursorEntry = stop.entry
    cursorChip = stop.chip
    menuFlick.contentY = 0
    Qt.callLater(scrollCursorIntoView)
    forceActiveFocus()
  }

  function openComposer(kind, target, inTab, preset, from) {
    if (!target) return
    item = target
    tab = String(inTab || "")
    returnTo = origin(from)
    mode = kind
    composer.start(kind, target, preset || {})
  }

  function openDate(target, inTab, from) {
    if (!target) return
    item = target
    tab = String(inTab || "")
    returnTo = origin(from)
    mode = "date"
    datePicker.start()
  }

  // The thread in the panel. Coming back to it from a reply box keeps its place.
  function openReader(target, inTab) {
    if (!target) return
    var same = item && reader.item && String(reader.item.topicId) === String(target.topicId)
      && String(item.id) === String(target.id)
    item = target
    tab = String(inTab || "")
    spamArmed = false
    mode = "read"
    if (same) reader.load()
    else reader.start(target)
    forceActiveFocus()
  }

  // Signed out: closed, and the email it showed, its thread and filters forgotten.
  function forget() {
    close()
    item = null
    openedRows = ({})
    rowFilters = ({})
    reader.forget()
  }

  function close() {
    if (!active) return
    mode = ""
    spamArmed = false
    closed()
  }

  function back() {
    if (mode === "menu") {
      if (menuFrom === "read") openReader(item, tab)
      else close()
    } else if (mode !== "read" && returnTo === "menu") openMenu(item, tab, "", "keep")
    else if (mode !== "read" && returnTo === "read") openReader(item, tab)
    else close()
  }

  // A choice from the menu, or a row key while the menu is open.
  function choose(action) {
    if (!action || !item) return
    var kind = action.kind
    if (kind === "primary") return choose(RowMenu.primaryAction(item, tab))
    if (kind === "menu" && mode !== "menu") { openMenu(item, tab, action.section || "", mode); return }
    if (kind === "menu") {
      var stop = RowMenu.firstStopInSection(entries, action.section || "", rowFilters)
      cursorEntry = stop.entry
      cursorChip = stop.chip
      scrollCursorIntoView()
      return
    }
    if (kind === "undo") { if (actions) actions.undoLast(); return }
    if (kind === "moreChips") {
      var rows = {}
      for (var key in openedRows) rows[key] = openedRows[key]
      rows[String(action.section)] = true
      focusFilter = String(action.section)
      openedRows = rows
      return
    }
    // Opening it elsewhere marks it seen there (Service.openNotification).
    if (kind === "open") { openRequested(item, action.via); close(); return }
    if (kind === "read") { openReader(item, tab); return }
    if (kind === "reply" || kind === "forward" || kind === "rename" || kind === "note" || kind === "newCollection") {
      openComposer(kind, item, tab, {}, mode)
      return
    }
    if (kind === "bubbleDate") { openDate(item, tab, mode); return }
    if (kind === "spam" && mode === "read") {
      // Spam has no undo: in the menu, so the chip can show "Sure? Spam".
      openMenu(item, tab, "", "read")
      for (var i = 0; i < entries.length; i++) {
        var chips = entries[i].chips || []
        for (var c = 0; c < chips.length; c++) if (chips[c].action.kind === "spam") { cursorEntry = i; cursorChip = c }
      }
      spamArmed = true
      scrollCursorIntoView()
      return
    }
    if (kind === "spam" && !spamArmed) { spamArmed = true; return }
    // Screening out has no undo here: the button asks twice.
    if (kind === "screenOut" && !spamArmed) { spamArmed = true; return }
    if (actions) actions.run(action, item, tab)
    close()
  }

  function setRowFilter(section, text) {
    var filters = {}
    for (var key in rowFilters) filters[key] = rowFilters[key]
    filters[String(section)] = String(text)
    rowFilters = filters
  }

  // Leaving the filter box (Esc, ↓, Enter): the keys go back to the menu, the cursor to the
  // row's first chip the filter lets through, or, with none, to the next row.
  function leaveRowFilter(field, entryIndex) {
    var stops = RowMenu.cursorStops(entries, rowFilters)
    var stop = null
    for (var i = 0; i < stops.length && stop === null; i++) if (stops[i].entry >= entryIndex) stop = stops[i]
    if (stop !== null) { cursorEntry = stop.entry; cursorChip = stop.chip }
    // Focus taken off the box first: forceActiveFocus on this FocusScope alone would hand
    // it straight back to the box (its focused child).
    focusFilter = ""
    field.focus = false
    forceActiveFocus()
    scrollCursorIntoView()
  }

  function current() {
    if (cursorEntry < 0 || cursorEntry >= entries.length) return null
    var entry = entries[cursorEntry]
    if (entry.chips) {
      if (cursorChip < 0 || cursorChip >= entry.chips.length) return null
      // A chip the filter box hides cannot be picked.
      if (entry.filter !== undefined && !RowMenu.matchesFilter(entry.chips[cursorChip], rowFilters[entry.filter])) return null
      return entry.chips[cursorChip].action
    }
    return entry.action || null
  }

  function moveCursor(dx, dy) {
    var stop = RowMenu.moveCursor(entries, cursorEntry, cursorChip, dx, dy, rowFilters)
    if (!stop || stop.entry < 0) return
    cursorEntry = stop.entry
    cursorChip = stop.chip
    if (!(current() && current().kind === "spam")) spamArmed = false
    scrollCursorIntoView()
  }

  function scrollCursorIntoView() {
    if (cursorEntry < 0 || cursorEntry >= menuColumn.children.length) return
    var target = menuColumn.children[cursorEntry]
    if (!target) return
    var top = target.y, bottom = target.y + target.height
    var margin = Style.space(6)
    if (top < menuFlick.contentY + margin) menuFlick.contentY = Math.max(0, top - margin)
    else if (bottom > menuFlick.contentY + menuFlick.height - margin)
      menuFlick.contentY = Math.min(Math.max(0, menuFlick.contentHeight - menuFlick.height), bottom + margin - menuFlick.height)
  }

  // The reader's keys: scrolling, a open all, and the row keys (R replies here).
  function readerKey(event) {
    var text = event.text
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    // A sender in the Screener: only scrolling and back; the buttons decide. A search
    // result: those, reply (⇧R, Enter) and forward (F).
    if (tab === "screener" || tab === "search") {
      var step = Style.space(48)
      if (event.key === Qt.Key_Escape || event.key === Qt.Key_Backspace || text === "q") close()
      else if (event.key === Qt.Key_Down || text === "j") reader.scrollBy(step)
      else if (event.key === Qt.Key_Up || text === "k") reader.scrollBy(-step)
      else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Space) reader.page(event.modifiers & Qt.ShiftModifier ? -1 : 1)
      else if (event.key === Qt.Key_PageUp) reader.page(-1)
      else if (text === "a") reader.expandAll()
      else if (tab === "search" && (text === "R" || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) choose({ kind: "reply" })
      else if (tab === "search" && (text === "f" || text === "F")) choose({ kind: "forward" })
      event.accepted = true
      return
    }
    var shift = (event.modifiers & Qt.ShiftModifier) !== 0
    var step = Style.space(48)
    if (event.key === Qt.Key_Escape || event.key === Qt.Key_Backspace || text === "q") close()
    else if (ctrl && event.key === Qt.Key_Z) choose({ kind: "undo" })
    else if (event.key === Qt.Key_Down || text === "j") reader.scrollBy(step)
    else if (event.key === Qt.Key_Up || text === "k") reader.scrollBy(-step)
    else if (event.key === Qt.Key_PageDown || (event.key === Qt.Key_Space && !shift)) reader.page(1)
    else if (event.key === Qt.Key_PageUp || (event.key === Qt.Key_Space && shift)) reader.page(-1)
    else if (event.key === Qt.Key_Home || text === "g") reader.toTop()
    else if (event.key === Qt.Key_End || text === "G") reader.toBottom()
    else if (text === "a") reader.expandAll()
    else if (event.key === Qt.Key_Menu || text === "m") choose({ kind: "menu" })
    else if (event.key === Qt.Key_Delete || text === "x") choose({ kind: "trash" })
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) choose({ kind: "reply" })
    else {
      var shortcut = RowMenu.shortcutFor(text)
      if (shortcut) choose(shortcut)
    }
    // Every other key stays here, so a stray letter never reaches the list behind.
    event.accepted = true
  }

  Keys.onPressed: function(event) {
    if (mode === "read") { readerKey(event); return }
    if (mode === "menu") menuKey(event)
  }

  // The menu's keys (also when the thread above it has the focus).
  function menuKey(event) {
    var text = event.text
    var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
    if (event.key === Qt.Key_Escape || text === "m" || event.key === Qt.Key_Menu) { back(); event.accepted = true; return }
    if (ctrl && event.key === Qt.Key_Z) { choose({ kind: "undo" }); event.accepted = true; return }
    if (event.key === Qt.Key_Down || text === "j") { moveCursor(0, 1); event.accepted = true; return }
    if (event.key === Qt.Key_Up || text === "k") { moveCursor(0, -1); event.accepted = true; return }
    if (event.key === Qt.Key_Right || text === "l") { moveCursor(1, 0); event.accepted = true; return }
    if (event.key === Qt.Key_Left || text === "h") { moveCursor(-1, 0); event.accepted = true; return }
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      choose(current()); event.accepted = true; return
    }
    if (event.key === Qt.Key_Delete || text === "x") { choose({ kind: "trash" }); event.accepted = true; return }
    var shortcut = RowMenu.shortcutFor(text)
    if (shortcut) { choose(shortcut); event.accepted = true; return }
    // Every other key stays here, so a stray letter never reaches the list behind.
    event.accepted = true
  }

  Rectangle {
    id: card
    anchors.fill: parent
    // The docked menu's own panel: padding, its title strip, and the gap under that.
    readonly property real menuPanelChrome: Style.space(8) * 2 + menuClose.implicitHeight + Style.space(4)
    // The least of the thread left in view above that menu.
    readonly property real menuReaderRoom: Style.space(150)
    // Under the thread, the same sum menuFlick's height takes back off (header margin, gap,
    // thread, gap, menu panel, bottom margin): any difference made a short email's menu scroll.
    implicitHeight: root.menuOverReader
      ? Style.space(10) + header.implicitHeight + Style.space(8) + Math.max(menuReaderRoom, reader.implicitHeight)
        + Style.space(12) + menuPanelChrome + menuColumn.implicitHeight + Style.space(10)
      : header.implicitHeight + Style.space(10) + (root.mode === "menu" ? menuColumn.implicitHeight
      : root.mode === "read" ? reader.implicitHeight
      : root.mode === "date" ? datePicker.implicitHeight : composer.implicitHeight) + Style.space(20)
    color: Commons.Color.popups.background
    border.color: Qt.alpha(root.foreground, 0.28)
    border.width: Math.max(1, Style.normalBorderWidth)
    radius: Style.cornerRadius

    // Clicks on the card stay on the card.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.AllButtons
      onClicked: function(mouse) { mouse.accepted = true }
    }

    Column {
      id: header
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(10)
      anchors.rightMargin: readerTools.visible ? readerTools.width + Style.space(18)
        : backButton.visible ? backButton.width + Style.space(18) : Style.space(10)
      spacing: Style.space(1)

      Text {
        width: parent.width
        text: root.item ? root.item.title : ""
        textFormat: Text.PlainText
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        text: root.item ? (root.item.creator || "") + root.boxSuffix
          + (root.mode === "read" && reader.messages.length > 1 ? " · " + reader.messages.length + " messages" : "") : ""
        textFormat: Text.PlainText
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    // The reader's ways back to the list: as it was, seen (or unseen, or popped), bubbled.
    Row {
      id: readerTools
      visible: root.mode === "read" || root.menuOverReader
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(10)
      spacing: Style.space(3)

      Repeater {
        model: !root.item ? [] : root.tab === "screener" ? [
          { icon: "\u{F004D}", tip: "Back to the list, still waiting (Esc)", action: { kind: "back" } },
          { icon: "\u{F03CC}", tip: "Open the Screener in " + root.openButtonLabel, action: { kind: "open", via: root.openButtonAction } }
        ] : root.tab === "search" ? [
          { icon: "\u{F004D}", tip: "Back to the results (Esc)", action: { kind: "back" } },
          { icon: "\u{F03CC}", tip: "Open in " + root.openButtonLabel, action: { kind: "open", via: root.openButtonAction } }
        ] : [
          { icon: "\u{F004D}", tip: "Back to the list, left as it was (Esc)", action: { kind: "back" } },
          root.tab === "bubble"
            ? { icon: "\u{F012C}", tip: "Pop the bubble, back to the list", action: root.seenAction }
            : root.item.unread
              ? { icon: "\u{F012C}", tip: "Mark seen, back to the list", action: root.seenAction }
              : { icon: "\u{F0209}", tip: "Mark unseen, back to the list", action: root.seenAction },
          { icon: "\u{F05E3}", tip: (root.tab === "bubble" ? "Change the bubble date" : "Bubble up on a day") + " (D)",
            action: { kind: "bubbleDate" } },
          // Where the ↗ button setting says, whatever OPEN EMAILS IN says.
          { icon: "\u{F03CC}", tip: "Open in " + root.openButtonLabel + (root.item.unread && !root.item.bubbledUp ? " (marks it seen)" : ""),
            action: { kind: "open", via: root.openButtonAction } }
        ]

        Button {
          required property var modelData
          iconText: modelData.icon
          tooltipText: modelData.tip
          foreground: root.foreground
          background: "transparent"
          accent: root.accent
          bordered: true
          fontFamily: root.fontFamily
          fontSize: Style.font.caption
          iconSize: Style.font.body
          horizontalPadding: Style.space(6)
          verticalPadding: Style.space(1)
          onClicked: {
            if (modelData.action.kind === "back") root.close()
            else root.choose(modelData.action)
          }
        }
      }
    }

    // The menu from the list: × closes it. The date picker's and the typing box's way back
    // (as Esc): to the email or the menu it came from, else to the list. The reader has its
    // own, with its tools; the menu docked under it has its own × (menuClose).
    Button {
      id: backButton
      visible: root.active && root.mode !== "read" && !root.menuOverReader
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(10)
      iconText: root.mode === "menu" ? "\u{F0156}" : "\u{F004D}"
      tooltipText: {
        if (root.mode === "menu") return "Close (Esc)"
        return (root.returnTo === "read" ? "Back to the email" : root.returnTo === "menu" ? "Back to the menu" : "Back to the list") + " (Esc)"
      }
      foreground: root.foreground
      background: "transparent"
      accent: root.accent
      bordered: true
      fontFamily: root.fontFamily
      fontSize: Style.font.caption
      iconSize: Style.font.body
      horizontalPadding: Style.space(6)
      verticalPadding: Style.space(1)
      onClicked: root.back()
    }

    // More… from the reader: its own panel under the thread, with a title and × (as Esc,
    // back to the email). The menu (menuFlick) sits inside it.
    Rectangle {
      id: menuPanel
      visible: root.menuOverReader
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: Style.space(10)
      height: menuFlick.height + card.menuPanelChrome
      color: "transparent"
      border.color: Qt.alpha(root.foreground, 0.28)
      border.width: Math.max(1, Style.normalBorderWidth)
      radius: Style.cornerRadius

      Text {
        anchors.left: parent.left
        anchors.verticalCenter: menuClose.verticalCenter
        anchors.leftMargin: Style.space(8)
        text: "MORE"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
      }

      Button {
        id: menuClose
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Style.space(8)
        iconText: "\u{F0156}"
        tooltipText: "Close (Esc)"
        foreground: root.foreground
        background: "transparent"
        accent: root.accent
        bordered: true
        fontFamily: root.fontFamily
        fontSize: Style.font.caption
        iconSize: Style.font.body
        horizontalPadding: Style.space(6)
        verticalPadding: Style.space(1)
        onClicked: root.back()
      }
    }

    Flickable {
      id: menuFlick
      visible: root.mode === "menu"
      anchors.left: parent.left
      anchors.right: parent.right
      // From the bottom up, sized here rather than anchored under the header (an anchor
      // switched off at run time left the height stuck at full). Under the thread, inside its
      // panel: as tall as it needs, leaving the thread at least a few lines; else everything
      // under the header. It scrolls only past that.
      anchors.bottom: parent.bottom
      anchors.margins: root.menuOverReader ? Style.space(18) : Style.space(10)
      height: root.menuOverReader
        ? Math.min(menuColumn.implicitHeight, Math.max(Style.space(80), card.height - (header.y + header.height)
            - Style.space(8) - card.menuReaderRoom - Style.space(12) - card.menuPanelChrome - Style.space(10)))
        : Math.max(0, card.height - (header.y + header.height + Style.space(6)) - Style.space(10))
      contentWidth: width
      contentHeight: menuColumn.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height
      ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

      Column {
        id: menuColumn
        width: menuFlick.width
        spacing: Style.space(2)

        Repeater {
          model: root.entries

          Item {
            id: entryItem
            required property var modelData
            required property int index
            readonly property bool isHeading: modelData.heading !== undefined
            readonly property bool isChips: !isHeading && modelData.chips !== undefined
            // The first choices: as big as a plain row, side by side.
            readonly property bool isBig: isChips && modelData.big === true
            width: menuColumn.width
            implicitHeight: isHeading ? (modelData.heading === "" ? Style.space(8) : headingText.implicitHeight + Style.space(6))
              : isBig ? bigRow.implicitHeight + Style.space(2)
              : isChips ? chipFlow.implicitHeight + Style.space(2) : plainRow.implicitHeight

            PanelSectionHeader {
              id: headingText
              visible: entryItem.isHeading && entryItem.modelData.heading !== ""
              anchors.bottom: parent.bottom
              text: entryItem.isHeading ? String(entryItem.modelData.heading).toUpperCase() : ""
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            CursorSurface {
              id: plainRow
              visible: !entryItem.isHeading && !entryItem.isChips
              width: parent.width
              implicitHeight: plainLabel.implicitHeight + Style.space(8)
              foreground: root.foreground
              hasCursor: root.cursorEntry === entryItem.index

              Text {
                id: plainLabel
                anchors.left: parent.left
                anchors.leftMargin: Style.space(7)
                anchors.verticalCenter: parent.verticalCenter
                text: entryItem.modelData.label || ""
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }

              Text {
                anchors.right: parent.right
                anchors.rightMargin: Style.space(7)
                anchors.verticalCenter: parent.verticalCenter
                text: entryItem.modelData.hint || ""
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: { root.cursorEntry = entryItem.index; root.cursorChip = -1 }
                onClicked: root.choose(entryItem.modelData.action)
              }
            }

            Row {
              id: bigRow
              visible: entryItem.isBig
              width: parent.width
              spacing: Style.space(4)
              readonly property int count: entryItem.isBig ? entryItem.modelData.chips.length : 1

              Repeater {
                model: entryItem.isBig ? entryItem.modelData.chips : []

                CursorSurface {
                  id: bigTile
                  required property var modelData
                  required property int index
                  width: (bigRow.width - bigRow.spacing * (bigRow.count - 1)) / bigRow.count
                  implicitHeight: bigLabel.implicitHeight + Style.space(8)
                  foreground: root.foreground
                  hasCursor: root.cursorEntry === entryItem.index && root.cursorChip === index
                  bordered: true

                  Text {
                    id: bigLabel
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(7)
                    anchors.right: bigHint.left
                    anchors.rightMargin: Style.space(4)
                    anchors.verticalCenter: parent.verticalCenter
                    text: bigTile.modelData.label || ""
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    elide: Text.ElideRight
                  }

                  Text {
                    id: bigHint
                    anchors.right: parent.right
                    anchors.rightMargin: Style.space(7)
                    anchors.verticalCenter: parent.verticalCenter
                    text: bigTile.modelData.hint || ""
                    textFormat: Text.PlainText
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  MouseArea {
                    id: bigMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: { root.cursorEntry = entryItem.index; root.cursorChip = bigTile.index }
                    onClicked: root.choose(bigTile.modelData.action)
                  }

                  PanelToolTip {
                    visible: bigMouse.containsMouse && !!bigTile.modelData.tip
                    text: bigTile.modelData.tip || ""
                    fontFamily: root.fontFamily
                  }
                }
              }
            }

            Flow {
              id: chipFlow
              visible: entryItem.isChips && !entryItem.isBig
              width: parent.width
              spacing: Style.space(4)

              // A row's label (Box, Collection, an Action workflow…); "" keeps the
              // room, so an unlabeled row lines up with labeled ones above it.
              Text {
                visible: entryItem.modelData.label !== undefined && entryItem.modelData.label !== null
                width: visible ? Style.space(72) : 0
                height: visible ? Style.space(24) : 0
                text: entryItem.modelData.label || ""
                textFormat: Text.PlainText
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
              }

              // An opened long row: a filter box on its own line above the chips (Esc or ↓
              // back to them).
              TextField {
                id: rowFilter
                visible: entryItem.modelData.filter !== undefined
                width: visible ? chipFlow.width : 0
                height: visible ? implicitHeight : 0
                placeholderText: "Filter " + (entryItem.modelData.filter === "label" ? "labels" : "collections") + "…"
                foreground: root.foreground
                accent: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                Component.onCompleted: if (entryItem.modelData.filter !== undefined) {
                  text = root.rowFilters[entryItem.modelData.filter] || ""
                  if (entryItem.modelData.filter === root.focusFilter) forceActiveFocus()
                }
                onTextChanged: if (entryItem.modelData.filter !== undefined) root.setRowFilter(entryItem.modelData.filter, text)
                // Back in a box left before (a click, say): it is the one being typed in.
                onActiveFocusChanged: if (activeFocus && entryItem.modelData.filter !== undefined) root.focusFilter = entryItem.modelData.filter
                Keys.onPressed: function(event) {
                  if (event.key === Qt.Key_Escape || event.key === Qt.Key_Down || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.leaveRowFilter(rowFilter, entryItem.index)
                    event.accepted = true
                  }
                }
              }

              Repeater {
                model: entryItem.isChips ? entryItem.modelData.chips : []

                Button {
                  id: chip
                  required property var modelData
                  required property int index
                  readonly property bool armed: modelData.action.kind === "spam" && root.spamArmed
                  visible: entryItem.modelData.filter === undefined || RowMenu.matchesFilter(modelData, root.rowFilters[entryItem.modelData.filter])
                  text: (modelData.checked ? "✓ " : "") + (armed ? "Sure? Spam" : modelData.label)
                  selected: modelData.checked === true || armed
                  hasCursor: root.cursorEntry === entryItem.index && root.cursorChip === index
                  foreground: modelData.danger ? root.urgent : root.foreground
                  background: "transparent"
                  accent: armed ? root.urgent : root.accent
                  bordered: true
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  horizontalPadding: Style.space(7)
                  verticalPadding: Style.space(2)
                  tooltipText: modelData.hint ? "Key: " + modelData.hint : ""
                  onHovered: function(isHovered) {
                    if (!isHovered) return
                    root.cursorEntry = entryItem.index
                    root.cursorChip = chip.index
                  }
                  onClicked: root.choose(modelData.action)
                }
              }
            }
          }
        }
      }
    }

    ThreadReader {
      id: reader
      objectName: "reader"
      // The email's text has the keys now: a filter box left for it doesn't take them back.
      onTextFocused: root.focusFilter = ""
      visible: root.mode === "read" || root.menuOverReader
      showButtons: root.mode === "read"
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: header.bottom
      anchors.bottom: root.menuOverReader ? menuPanel.top : parent.bottom
      anchors.bottomMargin: root.menuOverReader ? Style.space(12) : Style.space(10)
      anchors.margins: Style.space(10)
      anchors.topMargin: Style.space(8)
      maxHeight: root.readerMaxHeight
      tab: root.tab
      armed: root.spamArmed
      actions: root.actions
      foreground: root.foreground
      dim: root.dim
      urgent: root.urgent
      accent: root.accent
      fontFamily: root.fontFamily
      onLinkRequested: function(url) { root.linkRequested(url) }
      onActionRequested: function(action) { root.choose(action) }
      onKeyForwarded: function(event) { if (root.mode === "menu") root.menuKey(event); else root.readerKey(event) }
    }

    RowComposer {
      id: composer
      visible: root.composing
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: header.bottom
      anchors.margins: Style.space(10)
      anchors.topMargin: Style.space(8)
      actions: root.actions
      foreground: root.foreground
      dim: root.dim
      urgent: root.urgent
      accent: root.accent
      fontFamily: root.fontFamily
      onSubmitted: function(extra) {
        if (root.actions && root.actions.run({ kind: root.mode }, root.item, root.tab, extra)) root.close()
      }
      onCancelled: root.back()
    }

    BubbleDatePicker {
      id: datePicker
      visible: root.mode === "date"
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: header.bottom
      anchors.margins: Style.space(10)
      anchors.topMargin: Style.space(8)
      foreground: root.foreground
      dim: root.dim
      accent: root.accent
      fontFamily: root.fontFamily
      onPicked: function(day) {
        if (root.actions) root.actions.run({ kind: "bubbleDate" }, root.item, root.tab, { day: day })
        root.close()
      }
      onCancelled: root.back()
    }
  }
}
