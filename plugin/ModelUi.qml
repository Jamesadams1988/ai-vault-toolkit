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
        background: Surface {
            tint: panel.highlighted ? panel.tint : Theme.line
            emphasis: panel.highlighted ? 0.92 : 0.4
            radius: 9
        }
    }

    component Badge: Item {
        id: badge
        required property string label
        required property color tint
        property int diameter: Theme.compact ? 33 : 42
        implicitWidth: diameter; implicitHeight: diameter
        Layout.alignment: Qt.AlignVCenter
        Medallion { anchors.fill: parent; tint: badge.tint }
        VaultUi.Label {
            anchors.centerIn: parent
            font.pixelSize: Math.round(badge.diameter * (badge.label.length > 2 ? 0.33 : 0.40))
            font.weight: Font.Bold
            color: Theme.text
            text: badge.label
        }
    }

    component Chip: Item {
        id: chip
        required property string label
        property color tint: Theme.cyan
        property bool dot: true
        implicitWidth: chipText.implicitWidth + (dot ? 25 : 16)
        implicitHeight: chipText.implicitHeight + 7
        Surface { anchors.fill: parent; tint: chip.tint; emphasis: 0.44; radius: 5; halo: false }
        Row {
            anchors.centerIn: parent
            spacing: 4
            Rectangle {visible:chip.dot; anchors.verticalCenter:parent.verticalCenter; width:7;height:7;radius:4;color:chip.tint}
            VaultUi.Label {
                id: chipText
                text: chip.label
                font.pixelSize: 11
                font.weight: Font.Medium
            }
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
