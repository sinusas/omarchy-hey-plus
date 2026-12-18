import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
Item {
  id: root

  property real iconSize: Style.font.icon
  property color color: Commons.Color.foreground
  // The Bar icon setting: "hey" (the HEY logo) or a plain mail glyph.
  property string kind: "hey"
  readonly property var glyphs: ({
    "email": "\u{F01EE}", "email-outline": "\u{F01F0}", "inbox": "\u{F0687}",
    "mailbox": "\u{F06EE}", "at": "\u{F0065}", "wave": "\u{F1822}"
  })
  readonly property string glyph: glyphs[kind] || ""

  implicitWidth: iconSize
  implicitHeight: iconSize
  width: iconSize
  height: iconSize

  Image {
    id: sourceImage
    anchors.fill: parent
    source: Qt.resolvedUrl("hey.svg")
    sourceSize.width: Math.round(root.iconSize * Screen.devicePixelRatio)
    sourceSize.height: Math.round(root.iconSize * Screen.devicePixelRatio)
    fillMode: Image.PreserveAspectFit
    visible: false
    layer.enabled: true
  }

  Text {
    visible: root.glyph !== ""
    anchors.centerIn: parent
    text: root.glyph
    color: root.color
    font.family: Style.font.family
    font.pixelSize: Math.round(root.iconSize * 1.1)
  }

  MultiEffect {
    visible: root.glyph === ""
    anchors.fill: sourceImage
    source: sourceImage
    colorization: 1.0
    colorizationColor: root.color
  }
}
