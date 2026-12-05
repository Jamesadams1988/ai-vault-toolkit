import QtQuick
import QtQuick.Controls.Basic as Controls
import "style"

Rectangle {
    id: handle
    required property var group
    required property Item targetPane
    required property string title
    property bool inView: false
    property int paneIndex: -1
    property int paneCount: 0
    property Item hoveredPane: null
    function dropTarget(point) {
        for (const pane of group.panes) {
            if (!pane || !pane.visible || !pane.enabled || pane === targetPane) continue
            const pos = pane.mapFromItem(null, point.x, point.y)
            if (pos.x >= 0 && pos.y >= 0 && pos.x < pane.width && pos.y < pane.height) return pane
        }
        return null
    }
    readonly property bool editing: !!parent && parent.editing === true
    visible: editing && inView
    z: drag.pressed ? 20 : 2
    height: 24
    width: contents.width + 6
    radius: 5
    color: Theme.raised
    border.color: drag.pressed ? Theme.cyan : Theme.accent
    function place() {
        if (!editing || !targetPane || !targetPane.visible || !targetPane.enabled || !parent) {
            inView = false
            return
        }
        const list = group.visibleOrder()
        paneIndex = list.indexOf(title)
        paneCount = list.length
        if (paneCount < 2) { inView = false; return }
        const point = targetPane.mapToItem(parent, targetPane.width-3, 3)
        x = Math.max(1, point.x - width)
        y = point.y
        const center = mapToItem(null, width / 2, height / 2)
        for (let a = targetPane; a; a = a.parent) {
            if (!a.visible || !a.enabled) { inView = false; return }
            if (a.clip) {
                const local = a.mapFromItem(null, center.x, center.y)
                if (local.x < 0 || local.y < 0 || local.x > a.width || local.y > a.height) { inView = false; return }
            }
        }
        inView = y >= 0 && y + height <= parent.height && x < parent.width
    }
    Timer { running: handle.editing; interval: 65; repeat: true; triggeredOnStart: true; onTriggered: handle.place() }
    Rectangle {
        parent: handle.parent
        visible: !!handle.hoveredPane && handle.editing && drag.pressed
        readonly property point corner: visible ? handle.hoveredPane.mapToItem(parent,0,0) : Qt.point(0,0)
        x: corner.x; y: Math.max(0,corner.y)
        width: visible ? handle.hoveredPane.width : 0
        height: visible ? Math.max(0,Math.min(parent.height,corner.y + handle.hoveredPane.height) - y) : 0
        border.color: Theme.cyan; border.width: 2; radius: 7; color: Qt.alpha(Theme.cyan, .09)
        z: 1
    }
    Row {
        id: contents
        anchors.centerIn: parent
        spacing: 0
        Controls.ToolButton {
            height: 22; width: 19; text: "‹"; enabled: handle.paneIndex > 0
            Accessible.name: "Move " + handle.title + " earlier"
            onClicked: handle.group.step(handle.title,-1)
            contentItem: VaultUi.Label { text:"‹"; color: parent.enabled ? Theme.text : Theme.muted; horizontalAlignment:Text.AlignHCenter }
        }
        Item {
            height:22; width: label.implicitWidth + 10
            VaultUi.Label { id: label; anchors.centerIn:parent; text:"⠿ " + handle.title; color:Theme.accent; font.pixelSize:11 }
            MouseArea {
                id: drag
                anchors.fill:parent
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                Accessible.name: "Drag " + handle.title
                onPositionChanged: event => {
                    if (pressed) handle.hoveredPane = handle.dropTarget(mapToItem(null,event.x,event.y))
                }
                onCanceled: handle.hoveredPane = null
                onReleased: event => {
                    const next = handle.dropTarget(mapToItem(null,event.x,event.y))
                    handle.hoveredPane = null
                    if (next) handle.group.reorder(handle.title, handle.group.titles[handle.group.panes.indexOf(next)])
                }
            }
        }
        Controls.ToolButton {
            height:22; width:19; text:"›"; enabled:handle.paneIndex >= 0 && handle.paneIndex < handle.paneCount-1
            Accessible.name:"Move " + handle.title + " later"
            onClicked: handle.group.step(handle.title,1)
            contentItem: VaultUi.Label { text:"›"; color: parent.enabled ? Theme.text : Theme.muted; horizontalAlignment:Text.AlignHCenter }
        }
    }
}
