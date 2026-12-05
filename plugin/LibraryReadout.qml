import QtQuick
import QtQuick.Layouts
import "style"

Item {
    id: readout
    required property string value
    required property string label
    implicitHeight: Math.max(Theme.compact ? 34 : 38, contents.implicitHeight + 8)
    implicitWidth: 87
    Layout.fillWidth: true
    Surface {
        anchors.fill: parent
        neutral: true
        emphasis: 0.35
        radius: 5
    }
    ColumnLayout {
        id: contents
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
        spacing: 0
        VaultUi.Section {
            text: readout.value
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 14
        }
        VaultUi.Hint {
            text: readout.label
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 11
        }
    }
}
