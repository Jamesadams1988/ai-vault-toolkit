import QtQuick
import QtQuick.Controls.Basic as Controls
import "style"

Item {
    id: control
    required property string field
    required property var choices
    property string currentValue: ""
    property bool expanded: false
    readonly property var selectedChoice: choices.find(c => c[1] === currentValue) || choices[0] || []
    signal picked(string value)
    function choose(value) {
        expanded = false;
        picked(value);
    }
    implicitHeight: 30 + (expanded ? options.height + 3 : 0)
    implicitWidth: 150
    onVisibleChanged: if (!visible)
        expanded = false
    VaultUi.Action {
        width: parent.width
        height: 30
        text: (control.selectedChoice[0] || control.field) + "  ▾"
        Accessible.name: control.field + "   " + (control.selectedChoice[0] || "")
        selected: control.expanded
        onClicked: control.expanded = !control.expanded
    }
    ListView {
        id: options
        visible: control.expanded
        y: 33
        width: parent.width
        height: Math.min(174, contentHeight)
        clip: true
        keyNavigationEnabled: true
        model: visible ? control.choices : []
        delegate: VaultUi.Action {
            required property var modelData
            width: options.width
            implicitHeight: 28
            text: modelData[0]
            selected: modelData[1] === control.currentValue
            onClicked: control.choose(modelData[1])
        }
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
    }
}
