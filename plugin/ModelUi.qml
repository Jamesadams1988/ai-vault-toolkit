import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

Item {
    component Panel: Controls.Pane {
        id: panel
        property color tint: Theme.line
        property bool highlighted: false
        Layout.fillWidth: true
        padding: Theme.compact ? 9 : 14
        background: Rectangle {
            color: highlighted ? Qt.tint(Theme.panel, Qt.alpha(panel.tint, 0.07)) : Theme.panel
            radius: 9
            border.color: highlighted ? Qt.alpha(panel.tint, 0.65) : Theme.line
        }
    }

    component Badge: Rectangle {
        id: badge
        required property string label
        required property color tint
        property int diameter: Theme.compact ? 31 : 37
        implicitWidth: diameter
        implicitHeight: diameter
        Layout.alignment: Qt.AlignVCenter
        radius: width / 2
        color: Qt.tint(Theme.panel, Qt.alpha(tint, 0.16))
        border.width: 1.5
        border.color: tint
        Rectangle {
            anchors.fill:parent;anchors.margins:3;radius:width/2;color:"transparent"
            border.color:Qt.alpha(badge.tint,Theme.glow*0.38)
        }
        VaultUi.Label {
            anchors.centerIn: parent
            font.pixelSize: badge.label.length > 2 ? 11 : 14
            font.weight: Font.Bold
            color: badge.tint
            text: badge.label
        }
    }

    component Chip: Rectangle {
        id: chip
        required property string label
        property color tint: Theme.cyan
        implicitWidth: chipText.implicitWidth + 15
        implicitHeight: chipText.implicitHeight + 8
        radius: 5
        color: Qt.tint(Theme.panel, Qt.alpha(tint, 0.1))
        border.color: Qt.alpha(tint, 0.45)
        VaultUi.Label {
            id: chipText
            anchors.centerIn: parent
            text: chip.label
            color: chip.tint
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }
    }

    component Fact: RowLayout {
        required property string label
        required property string value
        property color valueColor: Theme.text
        Layout.fillWidth: true
        spacing: 10
        VaultUi.Hint { text: parent.label; Layout.preferredWidth: 90; Layout.minimumWidth: 0; Layout.fillWidth: true }
        VaultUi.Label {
            text: parent.value
            color: parent.valueColor
            font.pixelSize: 13
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredWidth: 115
            wrapMode: Text.WrapAnywhere
        }
    }

    component Title: ColumnLayout {
        required property string title
        property string subtitle
        Layout.fillWidth: true
        spacing: 2
        VaultUi.Heading { text: parent.title; Layout.fillWidth: true }
        VaultUi.Hint { visible: !!parent.subtitle; text: parent.subtitle; Layout.fillWidth: true }
    }
}
