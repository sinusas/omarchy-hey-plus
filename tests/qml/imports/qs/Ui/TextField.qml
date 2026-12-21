// Test stand-in for Omarchy's TextField: the same Qt Quick text field underneath, so focus
// and keys behave as they do in the shell.
import QtQuick
import QtQuick.Templates as T

T.TextField {
  property color foreground: "white"
  property color accent: "white"
  property bool hasCursor: false
  property real horizontalPadding: 0
  property real verticalPadding: 0
  implicitWidth: 120
  implicitHeight: 24
}
