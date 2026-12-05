import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

Controls.Button {
    id:control
    required property string detail
    required property string symbol
    Layout.fillWidth:true;implicitHeight:Theme.compact?48:55
    padding:9;hoverEnabled:true;Accessible.description:detail
    background:Surface {radius:7;tint:control.hovered||control.visualFocus?Theme.accent:Theme.line;neutral:!control.hovered&&!control.visualFocus;emphasis:0.74}
    contentItem:RowLayout {
        spacing:9
        NavGlyph {symbol:control.symbol;ink:Theme.text;implicitWidth:23;implicitHeight:23}
        ColumnLayout {Layout.fillWidth:true;spacing:2
            VaultUi.Section {text:control.text;Layout.fillWidth:true;font.pixelSize:14;maximumLineCount:1;elide:Text.ElideRight}
            VaultUi.Hint {text:control.detail;Layout.fillWidth:true;font.pixelSize:11;maximumLineCount:2;elide:Text.ElideRight}
        }
        VaultUi.Label {text:"›";font.pixelSize:18}
    }
}
