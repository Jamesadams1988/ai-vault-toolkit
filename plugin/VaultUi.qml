import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import "style"

Item {
    component Card: Rectangle {
        color: Theme.panel
        border.color: Theme.line
        radius: 9
    }
    component Label: Text {
        textFormat: Text.PlainText
        font.family: "Inter"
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
        font.pixelSize: 26
        font.weight: Font.DemiBold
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
        padding: Theme.compact ? 8 : 12
        topPadding: 6
        bottomPadding: 6
        implicitHeight: Theme.compact ? 28 : 34
        implicitWidth: implicitContentWidth + leftPadding + rightPadding
        hoverEnabled: true
        opacity: enabled ? 1 : 0.45
        contentItem: Label {
            text: button.text
            font.pixelSize: 12
            font.weight: Font.DemiBold
            color: button.primary ? (Theme.light ? "#ffffff" : "#171715") : button.selected ? Theme.accent : Theme.text
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 5
            color: button.primary ? Theme.accent : button.hovered || button.selected ? Theme.raised : "transparent"
            border.width: button.visualFocus ? 2 : button.primary || button.quiet ? 0 : 1
            border.color: button.visualFocus || button.selected ? Theme.accent : Qt.alpha(Theme.text, 0.23)
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }

    component Search: Controls.TextField {
        id: field
        implicitHeight: 40
        font.family: "Inter"
        font.pixelSize: 14
        leftPadding: 13
        rightPadding: 12
        color: Theme.text
        placeholderTextColor: Qt.alpha(Theme.text, 0.58)
        selectionColor: Theme.accent
        selectedTextColor: Theme.bg
        selectByMouse: true
        maximumLength: 180
        background: Rectangle {
            radius: 6
            color: Qt.alpha(Theme.text, 0.035)
            border.color: field.activeFocus ? Theme.accent : Qt.alpha(Theme.text, 0.28)
        }
    }

    component Section: Label {
        font.pixelSize: 13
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
