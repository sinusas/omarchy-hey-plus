import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "RowMenu.js" as RowMenu

// A month to pick the day an email bubbles up. Arrows (or h j k l) move a day or a
// week, Page Up/Down a month, Enter or Space picks, T is later today, Esc goes back. Days
// before today can't be picked. HEY brings a day back at 08:00 UTC (today: 18:00 UTC); the
// line under the month says what that is here.
FocusScope {
  id: root

  property color foreground: Commons.Color.foreground
  property color dim: Qt.darker(foreground, 1.55)
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family

  property string today: RowMenu.dayString(new Date())
  property string selected: ""
  property int viewYear: 2026
  property int viewMonth: 0
  readonly property var cells: RowMenu.monthGrid(viewYear, viewMonth)
  readonly property real cellWidth: Math.floor(width / 7)

  signal picked(string day)
  signal cancelled()

  implicitHeight: column.implicitHeight

  function start() {
    today = RowMenu.dayString(new Date())
    select(RowMenu.addDays(today, 1))
    forceActiveFocus()
  }

  function select(day) {
    if (day < today) day = today
    selected = day
    var parts = day.split("-")
    viewYear = Number(parts[0])
    viewMonth = Number(parts[1]) - 1
  }

  function showMonth(delta) {
    var first = new Date(viewYear, viewMonth + delta, 1)
    viewYear = first.getFullYear()
    viewMonth = first.getMonth()
  }

  Keys.onPressed: function(event) {
    var text = event.text
    if (event.key === Qt.Key_Escape) { cancelled(); event.accepted = true; return }
    if (event.key === Qt.Key_Left || text === "h") select(RowMenu.addDays(selected, -1))
    else if (event.key === Qt.Key_Right || text === "l") select(RowMenu.addDays(selected, 1))
    else if (event.key === Qt.Key_Up || text === "k") select(RowMenu.addDays(selected, -7))
    else if (event.key === Qt.Key_Down || text === "j") select(RowMenu.addDays(selected, 7))
    else if (event.key === Qt.Key_PageUp) select(RowMenu.addMonths(selected, -1))
    else if (event.key === Qt.Key_PageDown) select(RowMenu.addMonths(selected, 1))
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) picked(selected)
    else if (text === "t" || text === "T") picked(today)
    event.accepted = true
  }

  Column {
    id: column
    width: parent.width
    spacing: Style.space(6)

    Item {
      width: parent.width
      implicitHeight: Math.max(monthLabel.implicitHeight, laterToday.implicitHeight)

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(4)

        PanelActionButton {
          iconText: "󰅁"
          tooltipText: "Month before (Page Up)"
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: root.showMonth(-1)
        }

        Text {
          id: monthLabel
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(130)
          horizontalAlignment: Text.AlignHCenter
          text: RowMenu.monthTitle(root.viewYear, root.viewMonth)
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }

        PanelActionButton {
          iconText: "󰅂"
          tooltipText: "Month after (Page Down)"
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: root.showMonth(1)
        }
      }

      Button {
        id: laterToday
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: "Later today"
        tooltipText: "Key: T"
        bordered: true
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(2)
        onClicked: root.picked(root.today)
      }
    }

    Row {
      Repeater {
        model: ["S", "M", "T", "W", "T", "F", "S"]

        Text {
          required property var modelData
          width: root.cellWidth
          horizontalAlignment: Text.AlignHCenter
          text: modelData
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }
    }

    Grid {
      columns: 7

      Repeater {
        model: root.cells

        Rectangle {
          id: cell
          required property var modelData
          readonly property bool past: modelData.day < root.today
          readonly property bool isSelected: modelData.day === root.selected
          width: root.cellWidth
          height: Style.space(26)
          radius: Style.cornerRadius
          color: isSelected ? root.accent : cellMouse.containsMouse && !past ? Qt.alpha(root.foreground, 0.12) : "transparent"
          border.color: modelData.day === root.today ? root.accent : "transparent"
          border.width: Math.max(1, Style.normalBorderWidth)

          Text {
            anchors.centerIn: parent
            text: String(cell.modelData.date)
            textFormat: Text.PlainText
            color: cell.isSelected ? Commons.Color.popups.background : cell.modelData.inMonth ? root.foreground : root.dim
            opacity: cell.past ? 0.35 : 1
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: cell.isSelected
          }

          MouseArea {
            id: cellMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: !cell.past
            cursorShape: Qt.PointingHandCursor
            onClicked: root.picked(cell.modelData.day)
          }
        }
      }
    }

    Text {
      width: parent.width
      text: "Bubbles up " + RowMenu.shortDate(root.selected) + " at " + RowMenu.bubbleLocalTime(root.selected, root.today)
        + " (HEY's time)  ·  Enter picks · T later today · Esc back"
      textFormat: Text.PlainText
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      wrapMode: Text.Wrap
    }
  }
}
