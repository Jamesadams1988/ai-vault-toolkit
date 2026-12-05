import QtQuick
import QtQuick.Layouts
import "style"

Item {
    id: readout
    required property string value
    required property string label
    implicitHeight: Theme.compact ? 38 : 43
    implicitWidth: 87
    Layout.fillWidth: true
    Surface {
        anchors.fill: parent
        neutral: true
        emphasis: 0.35
        radius: 5
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 3
        spacing: 0
        VaultUi.Section {
            text: readout.value
            Layout.fillWidth: true
            maximumLineCount: 1
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 14
        }
        VaultUi.Hint {
            text: readout.label
            Layout.fillWidth: true
            maximumLineCount: 1
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 11
        }
    }
}
