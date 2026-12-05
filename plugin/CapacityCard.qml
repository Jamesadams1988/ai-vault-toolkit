import QtQuick
import QtQuick.Layouts
import "style"

Rectangle {
    id: card
    property string title: ""
    property string icon: ""
    property color edge: Theme.line
    property color inside: Theme.panel
    property int inset: Theme.compact ? 10 : 13
    property alias content: stack
    default property alias body: stack.data
    implicitHeight: stack.implicitHeight + 2 * inset
    implicitWidth: 190
    radius: 9
    color: inside
    border.color: edge
    border.width: 1
    ColumnLayout {
        id: stack
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: card.inset }
        spacing: Theme.compact ? 6 : 9
        RowLayout {
            visible: !!card.title
            Layout.fillWidth: true
            spacing: 8
            NavGlyph { visible: !!card.icon; symbol: card.icon; ink: Theme.muted; implicitWidth: 17; implicitHeight: 17 }
            VaultUi.Section { Layout.fillWidth: true; text: card.title; font.pixelSize: 15; font.weight: Font.DemiBold }
        }
    }
}
