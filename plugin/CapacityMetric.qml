import QtQuick
import QtQuick.Layouts
import "style"

Item {
    id: metric
    required property string value
    required property string label
    required property string detail
    required property string symbol
    required property color tint
    Layout.fillWidth: true; Layout.preferredWidth: 180
    implicitHeight: Theme.compact ? 51 : 60
    Surface {anchors.fill:parent; tint:metric.tint; emphasis:0.85; neutral:false; radius:8}
    RowLayout {
        anchors.fill:parent; anchors.leftMargin:12;anchors.rightMargin:8;spacing:9
        NavGlyph {symbol:metric.symbol;ink:metric.tint;implicitWidth:26;implicitHeight:26}
        ColumnLayout {
            Layout.fillWidth:true; spacing:1
            RowLayout {
                Layout.fillWidth:true;spacing:4
                VaultUi.Section {text:metric.value;font.pixelSize:Theme.compact?16:19;font.weight:Font.Bold;maximumLineCount:1}
                VaultUi.Label {text:metric.label;Layout.fillWidth:true;font.pixelSize:13;maximumLineCount:1;elide:Text.ElideRight}
            }
            VaultUi.Hint {text:metric.detail;Layout.fillWidth:true;maximumLineCount:1;elide:Text.ElideRight;font.pixelSize:11}
        }
    }
}
