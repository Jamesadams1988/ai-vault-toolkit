import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

Item {
    id: control
    required property string field
    required property var choices
    property string currentValue: ""
    property bool multiple: false
    property var draft: []
    readonly property var selectedValues: currentValue.split(",").filter(Boolean)
    readonly property var selectedChoice: choices.find(c => c[1] === currentValue) || choices[0] || []
    readonly property var matches: choices.filter(c => !query.text || c[0].toLowerCase().includes(query.text.toLowerCase()))
    signal picked(string value)
    implicitHeight: 30
    implicitWidth: 154
    function openMenu() { if (!popup.opened) popup.open() }
    function choose(value) {
        if (!multiple) {
            popup.close()
            picked(value)
        } else if (!value) draft = []
        else if (draft.includes(value)) draft = draft.filter(v => v !== value)
        else draft = draft.concat(value)
    }
    onVisibleChanged: if (!visible) popup.close()
    VaultUi.Action {
        id: anchor
        anchors.fill: parent
        text: (control.multiple && control.selectedValues.length > 1 ? control.selectedValues.length + " tasks" : control.selectedChoice[0] || control.field) + "  ▾"
        contentItem: RowLayout {
            VaultUi.Label {
                Layout.fillWidth: true
                text: anchor.text.slice(0,-3)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.NoWrap
                elide: Text.ElideMiddle
                font.pixelSize: 12
            }
            VaultUi.Label { text: "▾"; color: Theme.muted; font.pixelSize: 11 }
        }
        Accessible.name: control.field + "   " + text
        selected: popup.opened || (control.multiple && control.selectedValues.length > 0)
        onClicked: popup.opened ? popup.close() : popup.open()
    }
    Controls.Popup {
        id: popup
        y: control.height + 3
        width: Math.min(Math.max(control.width, control.multiple ? 260 : 210), control.Window.window?.width || 300)
        implicitHeight: body.implicitHeight + topPadding + bottomPadding
        padding: 8
        margins: 5
        focus: true
        closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutsideParent
        background: Rectangle { radius: 7; color: Theme.panel; border.color: Theme.line }
        onAboutToShow: { query.text = ""; control.draft = control.selectedValues.slice() }
        onOpened: {
            if (query.visible) query.forceActiveFocus()
            else options.forceActiveFocus()
        }
        onClosed: if (control.visible) anchor.forceActiveFocus()
        contentItem: ColumnLayout {
            id: body
            spacing: 4
            VaultUi.Search {
                id: query
                visible: control.choices.length > 10
                Layout.fillWidth: true
                implicitHeight: 30
                placeholderText: "Filter " + control.field.toLowerCase() + " options"
                Keys.onDownPressed: { options.forceActiveFocus(); options.currentIndex = 0 }
            }
            ListView {
                id: options
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(232, Math.max(28, control.matches.length * 29))
                model: popup.visible ? control.matches : []
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                keyNavigationEnabled: true
                currentIndex: 0
                Keys.onReturnPressed: if (currentIndex >= 0 && currentIndex < count) control.choose(control.matches[currentIndex][1])
                Keys.onSpacePressed: if (currentIndex >= 0 && currentIndex < count) control.choose(control.matches[currentIndex][1])
                Controls.ScrollBar.vertical: Controls.ScrollBar {}
                delegate: Controls.Button {
                    id: option
                    required property var modelData
                    required property int index
                    readonly property bool chosen: control.multiple ? (modelData[1] ? control.draft.includes(modelData[1]) : !control.draft.length) : modelData[1] === control.currentValue
                    width: options.width - (options.contentHeight > options.height ? 8 : 0)
                    height: 29
                    text: modelData[0]
                    Accessible.name: text
                    Accessible.checkable: true
                    Accessible.checked: chosen
                    hoverEnabled: true
                    onClicked: control.choose(modelData[1])
                    background: Rectangle {
                        color: option.hovered || (options.activeFocus && options.currentIndex === option.index) ? Theme.raised : "transparent"
                        border.color: option.visualFocus ? Theme.accent : "transparent"
                        radius: 4
                    }
                    contentItem: RowLayout {
                        spacing: 6
                        VaultUi.Label { text: option.chosen ? "✓" : ""; Layout.preferredWidth: 15; color: Theme.accent }
                        VaultUi.Label { text: option.text; Layout.fillWidth: true; font.pixelSize: 12; elide: Text.ElideMiddle; wrapMode: Text.NoWrap }
                    }
                }
                VaultUi.Hint { visible: !control.matches.length; text: "No matching options"; anchors.centerIn: parent }
            }
            RowLayout {
                visible: control.multiple
                Layout.fillWidth: true
                VaultUi.Hint { text: control.draft.length ? control.draft.length + " selected" : "All tasks"; Layout.fillWidth: true }
                VaultUi.Action {
                    text: "Apply tasks"; primary: true
                    onClicked: { popup.close(); control.picked(control.draft.join(",")) }
                }
            }
        }
    }
}
