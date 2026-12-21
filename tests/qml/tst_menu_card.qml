import QtQuick
import QtTest
import "../../src"

// The row menu's long-row filter with real key presses (second review, 2026-12-20).
TestCase {
  id: testCase
  name: "MenuCard"
  when: windowShown
  width: 500
  height: 900

  QtObject {
    id: fakeActions
    property var lookups: ({})
    function lookupsFor(account) {
      // Read so that a change to lookups (lists coming in) makes the menu again.
      var arrived = lookups.arrived === true
      return { loaded: true,
        workflows: arrived ? [{ id: "601", name: "Action", stages: [{ id: "1", name: "Do" }, { id: "2", name: "Done" }] }] : [],
        collections: Array.from({ length: 12 }, function(_, i) { return { id: String(100 + i), name: i === 11 ? "Yak" : "Trip " + (i + 1) } }),
        labels: Array.from({ length: 12 }, function(_, i) { return { id: String(i + 1), name: i === 11 ? "Zoo" : "Bird " + (i + 1) } }) }
    }
    function loadLookups() {}
    function cachedThread() { return null }
    function readThread() {}
    property var ran: []
    function run(action) { ran = ran.concat([action]); return true }
    function undoLast() {}
  }

  RowMenuCard {
    id: card
    width: 480
    height: 860
    actions: fakeActions
  }

  function openedLabels() {
    card.openMenu({ id: "1", topicId: "10", accountId: "", title: "Hi", creator: "Sam", labels: [] }, "unread", "", "")
    card.choose({ kind: "moreChips", section: "label" })
    wait(50)
    return card.entries.findIndex(function(e) { return e.filter === "label" })
  }

  function init() { fakeActions.ran = []; fakeActions.lookups = ({}) }

  function inFilterBox() {
    var focused = testCase.Window.activeFocusItem
    return !!focused && String(focused.placeholderText || "").indexOf("Filter") === 0
  }

  function test_typing_filters_and_each_way_out_gives_the_keys_back_to_the_menu() {
    var keys = [Qt.Key_Escape, Qt.Key_Down, Qt.Key_Return]
    for (var k = 0; k < keys.length; k++) {
      var row = openedLabels()
      verify(row >= 0)
      keyClick(Qt.Key_Z)
      compare(card.rowFilters.label, "z")
      verify(inFilterBox(), "the filter box has the keys while typing")
      keyClick(keys[k])
      verify(!inFilterBox(), "key " + keys[k] + " gives the keys back to the menu")
      compare(testCase.Window.activeFocusItem, card)
      // The cursor is on Zoo, the one chip that shows.
      compare(card.cursorEntry, row)
      compare(card.cursorChip, 11)
      card.close()
    }
  }

  function test_hidden_chips_cannot_be_reached_or_picked() {
    var row = openedLabels()
    keyClick(Qt.Key_Z)
    keyClick(Qt.Key_Down)
    keyClick(Qt.Key_Left)
    compare(card.cursorChip, 11)
    keyClick(Qt.Key_Return)
    compare(fakeActions.ran.length, 1)
    compare(fakeActions.ran[0].labelName, "Zoo")
  }

  function test_no_match_selects_nothing_in_that_row() {
    var row = openedLabels()
    keyClick(Qt.Key_Q)
    keyClick(Qt.Key_Q)
    keyClick(Qt.Key_Down)
    verify(!inFilterBox())
    verify(card.cursorEntry !== row)
    card.cursorEntry = row
    card.cursorChip = 0
    compare(card.current(), null)
  }

  function test_more_from_a_short_email_is_tall_enough_not_to_scroll() {
    card.openReader({ id: "1", topicId: "10", accountId: "", title: "Hi", creator: "Sam", labels: [] }, "unread")
    card.choose({ kind: "menu" })
    verify(card.menuOverReader)
    wait(50)
    card.height = card.implicitHeight
    wait(50)
    compare(card.height, card.implicitHeight)
    verify(!card.menuScrolls, "the menu fits the card it asked for")
    card.close()
    card.height = 860
  }

  function filterBoxText() {
    var focused = testCase.Window.activeFocusItem
    return inFilterBox() ? String(focused.placeholderText) : ""
  }

  function test_only_the_row_just_opened_takes_the_keys() {
    openedLabels()
    compare(filterBoxText(), "Filter labels…")
    keyClick(Qt.Key_Escape)
    card.choose({ kind: "moreChips", section: "collection" })
    wait(50)
    compare(filterBoxText(), "Filter collections…")
    card.close()
  }

  function test_a_filter_box_left_does_not_take_the_keys_back_later() {
    openedLabels()
    verify(inFilterBox())
    keyClick(Qt.Key_Escape)
    verify(!inFilterBox())
    // The date picker, then back: the menu is made again with the label row still open.
    card.choose({ kind: "bubbleDate" })
    compare(card.mode, "date")
    card.back()
    wait(50)
    compare(card.mode, "menu")
    verify(card.entries.findIndex(function(e) { return e.filter === "label" }) >= 0)
    verify(!inFilterBox(), "the menu keeps the keys")
    card.close()
  }

  function test_the_filter_box_keeps_the_keys_while_lists_come_in() {
    openedLabels()
    keyClick(Qt.Key_Z)
    var count = card.entries.length
    // Workflows come in: the menu gains rows and is made again.
    fakeActions.lookups = ({ arrived: true })
    wait(50)
    verify(card.entries.length > count)
    keyClick(Qt.Key_X)
    compare(card.rowFilters.label, "zx")
    verify(inFilterBox())
    compare(fakeActions.ran.length, 0, "x went to the box, not to Trash")
    card.close()
  }

  function test_a_filter_box_clicked_again_keeps_the_keys_while_lists_come_in() {
    openedLabels()
    var field = testCase.Window.activeFocusItem
    verify(inFilterBox())
    keyClick(Qt.Key_Escape)
    verify(!inFilterBox())
    // Back into the box (a click or Tab gives it focus the same way).
    field.forceActiveFocus()
    verify(inFilterBox())
    keyClick(Qt.Key_Z)
    fakeActions.lookups = ({ arrived: true })
    wait(50)
    keyClick(Qt.Key_X)
    compare(card.rowFilters.label, "zx")
    compare(fakeActions.ran.length, 0, "x went to the box, not to Trash")
    card.close()
  }

  function test_a_filter_box_left_for_the_emails_text_does_not_take_the_keys_back() {
    card.openReader({ id: "1", topicId: "10", accountId: "", title: "Hi", creator: "Sam", labels: [] }, "unread")
    card.choose({ kind: "menu" })
    verify(card.menuOverReader)
    card.choose({ kind: "moreChips", section: "label" })
    wait(50)
    var field = testCase.Window.activeFocusItem
    verify(inFilterBox())
    keyClick(Qt.Key_Escape)
    field.forceActiveFocus()
    verify(inFilterBox())
    // A click in the email's text (to select some) gives it the focus.
    var reader = findChild(card, "reader")
    verify(reader !== null)
    reader.forceActiveFocus()
    reader.textFocused()
    verify(!inFilterBox())
    fakeActions.lookups = ({ arrived: true })
    wait(50)
    verify(!inFilterBox(), "lists coming in leave the keys where they are")
    card.close()
  }

  function test_a_section_key_skips_chips_the_filter_hides() {
    card.openMenu({ id: "1", topicId: "10", accountId: "", title: "Hi", creator: "Sam", labels: [] }, "unread", "", "")
    card.choose({ kind: "moreChips", section: "collection" })
    wait(50)
    keyClick(Qt.Key_Y)
    keyClick(Qt.Key_Escape)
    keyClick(Qt.Key_C)
    var row = card.entries.findIndex(function(e) { return e.filter === "collection" })
    compare(card.cursorEntry, row)
    compare(card.cursorChip, 11)
    verify(card.current() !== null)
    card.close()
  }
}
