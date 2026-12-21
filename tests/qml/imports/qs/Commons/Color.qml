pragma Singleton
import QtQuick

QtObject {
  readonly property var popups: ({
    text: "#eeeeee",
    background: "#111111",
    border: "#666666"
  })
  readonly property color accent: "#77aa88"
  readonly property color foreground: "#eeeeee"
  readonly property color urgent: "#dd6655"
}
