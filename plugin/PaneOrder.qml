import QtQuick
import "style"

QtObject {
    id: group
    required property string scope
    required property var panes
    required property var titles
    property var handles: []
    property var layer: null
    property bool ready: false
    readonly property var saved: Theme.prefs.orders?.[scope] || []
    function order() {
        const ids = saved.filter((name,i) => titles.includes(name) && saved.indexOf(name) === i)
        return ids.concat(titles.filter(name => !ids.includes(name)))
    }
    function reorder(name, destination) {
        const list = order()
        const a = list.indexOf(name), b = list.indexOf(destination)
        if (a < 0 || b < 0 || a === b) return
        list.splice(a, 1)
        list.splice(b, 0, name)
        Theme.setPreference("orders", Object.assign({}, Theme.prefs.orders || {}, {[scope]:list}))
    }
    function visibleOrder() {
        return order().filter(name => { const p = panes[titles.indexOf(name)]; return p && p.visible && p.enabled })
    }
    function step(name, delta) {
        const list = visibleOrder()
        const to = list.indexOf(name) + delta
        if (to >= 0 && to < list.length) reorder(name, list[to])
    }
    function apply() {
        if (!ready || !panes.length || !panes[0]) return
        const parentItem = panes[0].parent
        if (!parentItem || panes.some(p => !p || p.parent !== parentItem)) return
        const wanted = order().map(k => panes[titles.indexOf(k)])
        const children = Array.from(parentItem.children)
        const sortable = children.filter(c => panes.includes(c))
        if (sortable.every((p,i) => p === wanted[i])) return
        // Qt Quick layouts place siblings in visual child order. Keep fixed siblings in their slots.
        let idx = 0
        const sequence = children.map(child => panes.includes(child) ? wanted[idx++] : child)
        const first = children.findIndex((child,i) => child !== sequence[i])
        for (const child of sequence.slice(first)) {
            child.parent = parking
            child.parent = parentItem
        }
    }
    property Item parking: Item {}
    function connectLayer() {
        if (!ready || !panes[0]) return
        let ancestor = panes[0].parent
        while (ancestor && !ancestor.arrangementLayer) ancestor = ancestor.parent
        if (!ancestor) return
        layer = ancestor.arrangementLayer
        handles = panes.map((pane, i) => factory.createObject(layer, {group:group, targetPane:pane, title:titles[i]}))
    }
    property Component factory: Component { PaneHandle {} }
    onSavedChanged: if (ready) Qt.callLater(apply)
    Component.onCompleted: { ready = true; Qt.callLater(connectLayer); Qt.callLater(apply) }
    Component.onDestruction: { for (const h of handles) if (h) h.destroy() }
}
