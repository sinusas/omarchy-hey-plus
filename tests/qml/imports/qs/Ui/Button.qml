// Test stand-in for Omarchy's Button: a clickable box with the properties the plugin sets.
import QtQuick

Rectangle {
  id: root
  property string text: ""
  property string iconText: ""
  property string tooltipText: ""
  property color background: "transparent"
  property bool danger: false
  property bool compact: false
  property color foreground: "white"
  property color accent: "white"
  property bool selected: false
  property bool hasCursor: false
  property bool bordered: false
  property bool focusable: false
  property string fontFamily: ""
  property real fontSize: 12
  property real iconSize: 12
  property real horizontalPadding: 0
  property real verticalPadding: 0
  signal clicked()
  signal hovered(bool isHovered)
  implicitWidth: Math.max(24, label.implicitWidth + 2 * horizontalPadding)
  implicitHeight: 24
  Text { id: label; anchors.centerIn: parent; text: root.text || root.iconText }
  MouseArea { anchors.fill: parent; onClicked: root.clicked() }
}
