import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

Controls.Button {
    id: choice
    required property bool chosen
    property color tint: Theme.accent
    property color swatch: "transparent"
    property string symbol: ""
    implicitHeight: 30
    implicitWidth: line.implicitWidth + 18
    leftPadding: 8
    rightPadding: 8
    topPadding: 4
    bottomPadding: 4
    hoverEnabled: true
    background: Surface {
        tint: choice.chosen ? choice.tint : Theme.line
        emphasis: choice.chosen ? .93 : .35
        radius: 5
    }
    contentItem: Item {
        Row {
            id: line
            spacing: 5
            anchors.centerIn: parent
            Rectangle {
                visible: choice.swatch.a > 0
                width: 13
                height: 13
                anchors.verticalCenter: parent.verticalCenter
                radius: 3
                color: choice.swatch
                border.color: Qt.lighter(choice.swatch, 1.18)
            }
            NavGlyph {
                visible: !!choice.symbol
                symbol: choice.symbol
                ink: choice.chosen ? choice.tint : Theme.muted
                implicitWidth: 16
                implicitHeight: 16
                anchors.verticalCenter: parent.verticalCenter
            }
            VaultUi.Label {
                text: choice.text
                color: choice.chosen ? choice.tint : Theme.text
                font.bold: choice.chosen
                font.pixelSize: 12
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
