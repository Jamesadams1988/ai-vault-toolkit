import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import "style"

Item {
    component Card: Rectangle {
        id: card
        property color surfaceTint: Theme.line
        color: "transparent"
        radius: 9
        Surface { anchors.fill: parent; tint: card.surfaceTint; radius: card.radius }
    }
    component Label: Text {
        textFormat: Text.PlainText
        font.family: Theme.fontFamily
        font.pixelSize: 14
        color: Theme.text
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
    }

    component Hint: Label {
        font.pixelSize: 12
        color: Theme.muted
    }

    component Heading: Label {
        font.pixelSize: Theme.compact ? 24 : 28
        font.weight: Font.Bold
        font.letterSpacing: -0.65
    }

    component Rule: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Theme.line
    }

    component Action: Controls.Button {
        id: button
        property bool primary: false
        property bool quiet: false
        property bool selected: false
        property color tint: Theme.accent
        property string glyph: ({"Open app":"external","Auto optimize":"live","Load model":"download",
                                 "Save workspace":"save","Manage":"settings","Search":"find","Download":"download",
                                 "Review changes":"capacity","Attach and optimize":"link","Model source":"external",
                                 "Inspect":"find","Unload":"stop"})[text] || ""
        padding: Theme.compact ? 8 : 11
        topPadding: 4; bottomPadding: 4
        implicitHeight: Theme.compact ? 28 : 33
        implicitWidth: Math.max(26, buttonLabel.implicitWidth + leftPadding + rightPadding + (glyph ? 19 : 0))
        hoverEnabled: true
        opacity: enabled ? 1 : 0.48
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 5
                NavGlyph {
                    visible: !!button.glyph
                    symbol: button.glyph
                    ink: button.primary || button.selected ? button.tint : Theme.muted
                    width: 14; height: 14; anchors.verticalCenter:parent.verticalCenter
                }
                Label {
                    id:buttonLabel
                    text: button.text
                    font.pixelSize: button.primary ? 14 : 12
                    font.weight: button.primary || button.selected ? Font.DemiBold : Font.Medium
                    color: button.primary || button.selected ? button.tint : Theme.text
                    wrapMode: Text.NoWrap
                }
            }
        }
        background: Surface {
            visible: !button.quiet || button.hovered || button.visualFocus || button.selected
            tint: button.primary || button.selected || button.visualFocus ? button.tint : Theme.line
            emphasis: button.primary || button.selected ? 1 : 0.42
            inset: button.down
            radius: 5
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }

    component Search: Controls.TextField {
        id: field
        implicitHeight: 40
        font.family: Theme.fontFamily
        font.pixelSize: 14
        leftPadding: 13
        rightPadding: 12
        color: Theme.text
        placeholderTextColor: Theme.muted
        selectionColor: Theme.accent
        selectedTextColor: Theme.bg
        selectByMouse: true
        maximumLength: 180
        background: Surface {
            inset:true; radius:6; tint:field.activeFocus ? Theme.accent : Theme.line
        }
    }

    component Section: Label {
        font.pixelSize: 14
        font.weight: Font.DemiBold
    }

    component ListRow: RowLayout {
        id: row
        required property string title
        property string detail: ""
        property string note: ""
        spacing: 12
        Layout.fillWidth: true
        Layout.minimumHeight: Theme.compact ? 42 : 55
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Label {
                Layout.fillWidth: true
                text: row.title
                font.weight: Font.DemiBold
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Hint {
                Layout.fillWidth: true
                visible: text.length > 0
                text: row.detail
                maximumLineCount: 3
                elide: Text.ElideMiddle
            }
            Hint {
                Layout.fillWidth: true
                visible: text.length > 0
                text: row.note
                maximumLineCount: 3
                elide: Text.ElideRight
            }
        }
    }

    component Scroller: Controls.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: availableWidth
        rightPadding: effectiveScrollBarWidth > 0 ? effectiveScrollBarWidth + 4 : 0
        Controls.ScrollBar.horizontal.policy: Controls.ScrollBar.AlwaysOff
    }
}
