import QtQuick
import QtQuick.Controls.Basic as Controls
import QtQuick.Layouts
import qs.Commons as Commons

Item {
    component Label: Text {
        textFormat: Text.PlainText
        font.family: "Inter"
        font.pixelSize: 14
        color: Commons.Color.popups.text
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
    }

    component Hint: Label {
        font.pixelSize: 12
        opacity: 0.72
    }

    component Heading: Label {
        font.pixelSize: 26
        font.weight: Font.DemiBold
    }

    component Rule: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Commons.Color.popups.text
        opacity: 0.13
    }

    component Action: Controls.Button {
        id: button
        property bool primary: false
        property bool quiet: false
        property bool selected: false
        padding: 12
        topPadding: 6
        bottomPadding: 6
        implicitHeight: 32
        implicitWidth: implicitContentWidth + leftPadding + rightPadding
        hoverEnabled: true
        opacity: enabled ? 1 : 0.45
        contentItem: Label {
            text: button.text
            font.pixelSize: 12
            font.weight: Font.DemiBold
            color: button.primary ? Commons.Color.background : button.selected ? Commons.Color.accent : Commons.Color.popups.text
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 5
            color: button.primary ? Commons.Color.accent : button.hovered || button.selected ? Commons.Color.menu.selectedBackground : "transparent"
            border.width: button.visualFocus ? 2 : button.primary || button.quiet ? 0 : 1
            border.color: button.visualFocus || button.selected ? Commons.Color.accent : Qt.alpha(Commons.Color.popups.text, 0.23)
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
        color: Commons.Color.popups.text
        placeholderTextColor: Qt.alpha(Commons.Color.popups.text, 0.58)
        selectionColor: Commons.Color.accent
        selectedTextColor: Commons.Color.background
        selectByMouse: true
        maximumLength: 180
        background: Rectangle {
            radius: 6
            color: Qt.alpha(Commons.Color.popups.text, 0.035)
            border.color: field.activeFocus ? Commons.Color.accent : Qt.alpha(Commons.Color.popups.text, 0.28)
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
        Layout.minimumHeight: 55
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
