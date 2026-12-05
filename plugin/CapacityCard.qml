import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

Item {
    id: card
    property string title: ""
    property string subtitle: ""
    property string icon: ""
    property color edge: Theme.line
    property bool illuminated: false
    property string headerSymbol: ""
    property string headerAction: ""
    property int inset: Theme.compact ? 9 : 12
    property alias content: stack
    default property alias body: stack.data
    signal headerClicked()
    implicitHeight: stack.implicitHeight + 2*inset
    implicitWidth: 190
    Surface {
        anchors.fill: parent
        radius: 10; tint: card.edge
        neutral: !card.illuminated
        emphasis: card.illuminated ? 0.94 : 0.35
    }
    Rectangle {
        anchors.fill:parent; anchors.margins:3;radius:8
        visible:card.illuminated
        gradient:Gradient {
            GradientStop {position:0;color:Qt.alpha(Theme.bg,0.51)}
            GradientStop {position:0.57;color:Qt.alpha(Theme.bg,0.81)}
            GradientStop {position:1;color:Qt.alpha(Theme.bg,0.62)}
        }
    }
    ColumnLayout {
        id: stack
        anchors {left:parent.left;right:parent.right;top:parent.top;margins:card.inset}
        spacing: Theme.compact ? 6 : 9
        RowLayout {
            visible: !!card.title
            Layout.fillWidth: true; spacing: 8
            NavGlyph {visible: !!card.icon; symbol:card.icon; ink:Theme.text; implicitWidth:21; implicitHeight:21}
            VaultUi.Section {Layout.fillWidth:true; text:card.title; font.pixelSize:Theme.compact?15:17; font.weight:Font.Bold}
            VaultUi.Hint {
                id: subtitleText
                visible: !!card.subtitle
                text: card.subtitle
                font.pixelSize: 12
                Layout.preferredWidth: Math.min(subtitleSize.advanceWidth + 2, card.width * 0.5)
                Layout.maximumWidth: card.width * 0.5
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
                horizontalAlignment: Text.AlignRight
                TextMetrics { id: subtitleSize; text: card.subtitle; font: subtitleText.font }
            }
            Controls.Button {
                id: extra; visible:!!card.headerAction; Accessible.name:card.headerAction
                implicitWidth:28; implicitHeight:26
                background:Rectangle {radius:4;color:extra.hovered||extra.visualFocus?Theme.raised:"transparent"}
                contentItem:NavGlyph {symbol:card.headerSymbol;ink:Theme.text}
                onClicked:card.headerClicked()
            }
        }
        Rectangle {visible:!!card.title;Layout.fillWidth:true;implicitHeight:1;color:Qt.alpha(Theme.muted,0.32)}
    }
}
