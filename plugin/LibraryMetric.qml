import QtQuick
import QtQuick.Layouts
import "style"

Item {
    id: metric
    required property string value
    required property string label
    required property string symbol
    required property color tint
    implicitHeight: Theme.compact ? 47 : 56
    implicitWidth: 145
    Layout.fillWidth: true
    Surface {
        anchors.fill: parent
        neutral: false
        tint: metric.tint
        emphasis: 0.8
        radius: 7
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 8
        spacing: 10
        NavGlyph {
            symbol: metric.symbol
            ink: metric.tint
            implicitWidth: 27
            implicitHeight: 27
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            VaultUi.Label {
                text: metric.value
                font.pixelSize: 17
                font.weight: Font.Bold
                Layout.fillWidth: true
                maximumLineCount: 1
                elide: Text.ElideRight
            }
            VaultUi.Hint {
                text: metric.label
                font.pixelSize: 12
                Layout.fillWidth: true
                maximumLineCount: 1
                elide: Text.ElideRight
            }
        }
    }
}
