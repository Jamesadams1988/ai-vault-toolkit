import QtQuick
import QtTest
import QtQuick.Controls.Basic as Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import "Installed plugin/plugin" as Vault

ShellRoot {
    PanelWindow {
        anchors { left: true; top: true; right: true }
        implicitHeight: 32
        PluginBarApi {
            id: host
            pluginId: "local.ai-vault"
            moduleName: "local.ai-vault"
            barSize: 32
        }
        Vault.BarWidget {
            id: widget
            width: implicitWidth
            height: 32
            bar: host
            Component.onCompleted: open()
            TestEvent { id: events }
            function paneHandle(title) {
                function visit(item) {
                    if (!item || !item.visible) return null
                    if (item.title === title && item.targetPane) return item
                    for (const child of item.children || []) {
                        const found = visit(child)
                        if (found) return found
                    }
                    return null
                }
                for (const child of widget.data)
                    if (child.owner === widget && child.contentItem)
                        for (const item of child.contentItem) {
                            const found = visit(item)
                            if (found) return found
                        }
                return null
            }
            IpcHandler {
                target: "test"

                function state(): string {
                    return JSON.stringify({
                        page: widget.page, source: widget.source, query: widget.findText, findFilters: widget.findFilters,
                        results: widget.results.map(row => row.id), error: widget.findError,
                        optimization: widget.optimizationRecord, advisor: widget.advisor, harnesses: widget.harnessDirectory, options: widget.options, busy: widget.working, addons: widget.addonResults.length,
                        instances: widget.runningModels.length, message: widget.feedback,
                        preview: widget.previewData, previewId: widget.previewId, compact: widget.compactPanel,
                        appearance: widget.appearance, samples: widget.history.samples.length,
                        events: widget.history.events, workspaces: widget.inventory.workspaces || []
                    })
                }

                function panePosition(title: string): string {
                    const handle = widget.paneHandle(title)
                    if (!handle) return "null"
                    const point = handle.targetPane.mapToItem(null, 0, 0)
                    return JSON.stringify([point.x, point.y])
                }

                function dragPane(from: string, to: string): bool {
                    const src = widget.paneHandle(from), dest = widget.paneHandle(to)
                    if (!src || !dest) return false
                    const point = dest.mapToItem(src, dest.width / 2, dest.height / 2)
                    events.mousePress(src, src.width/2, src.height/2, Qt.LeftButton, Qt.NoModifier, 5)
                    events.mouseMove(src, point.x, point.y, 25, Qt.LeftButton, Qt.NoModifier)
                    events.mouseRelease(src, point.x, point.y, Qt.LeftButton, Qt.NoModifier, 5)
                    return true
                }

                function rewind(): string {
                    function visit(item) {
                        if (!item || !item.visible) return null
                        if (item.moved && item.Accessible.name === "Chart history time") {
                            let live = item.parent
                            while (live && live.windowEnd === undefined) live = live.parent
                            if (!live) return null
                            const before = live.windowEnd
                            events.mouseClick(item, item.width * .25, item.height / 2, Qt.LeftButton, Qt.NoModifier, 5)
                            return [before, live.windowEnd]
                        }
                        for (const child of item.children || []) {
                            const found = visit(child)
                            if (found) return found
                        }
                        return null
                    }
                    for (const child of widget.data)
                        if (child.owner === widget && child.contentItem)
                            for (const content of child.contentItem) {
                                const values = visit(content)
                                if (values) return JSON.stringify(values)
                            }
                    return "null"
                }

                // Send a real Qt pointer event to a visible control at its rendered position.
                function click(label: string): bool {
                    function visit(item) {
                        if (!item || !item.visible) return false
                        if ((item.clicked && (item.text === label || item.Accessible.name === label) || item.placeholderText === label) && item.enabled) {
                            // Move the actual scroll viewport before dispatching the pointer event.
                            for (let view = item.parent; view; view = view.parent) {
                                if (view.contentY === undefined || view.contentHeight <= view.height) continue
                                const y = item.mapToItem(view, item.width / 2, item.height / 2).y
                                if (y < 0 || y >= view.height)
                                    view.contentY = Math.max(view.originY, Math.min(view.originY + view.contentHeight - view.height,
                                        view.contentY + y - view.height / 2))
                            }
                            return events.mouseClick(item, item.width / 2, item.height / 2,
                                                     Qt.LeftButton, Qt.NoModifier, 5)
                        }
                        for (const child of item.children || []) if (visit(child)) return true
                        return false
                    }
                    for (const child of widget.data) {
                        if (child.owner === widget && child.contentItem) {
                            for (const content of child.contentItem) {
                                if (visit(content.Controls.Overlay.overlay) || visit(content)) return true
                            }
                        }
                    }
                    return false
                }
            }
        }
    }
}
