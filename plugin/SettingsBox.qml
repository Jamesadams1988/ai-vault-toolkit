import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

Item {
    id: box
    default property alias contents: stack.data
    property string title: ""
    property string subtitle: ""
    property string symbol: ""
    implicitHeight: stack.implicitHeight + 24
    Layout.fillWidth: true
    Surface {
        anchors.fill: parent
        neutral: true
        radius: 8
    }
    ColumnLayout {
        id: stack
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 12
        }
        spacing: Theme.compact ? 5 : 7
        RowLayout {
            Layout.fillWidth: true
            visible: !!box.title
            NavGlyph {
                visible: !!box.symbol
                symbol: box.symbol
                ink: Theme.text
            }
            VaultUi.Heading {
                text: box.title
                Layout.fillWidth: true
                font.pixelSize: 21
            }
        }
        VaultUi.Hint {
            visible: !!box.subtitle
            text: box.subtitle
            Layout.fillWidth: true
            font.pixelSize: 12
        }
        VaultUi.Rule {
            visible: !!box.title
        }
    }
}
