import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.Ui
import "vault" as Vault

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
            IpcHandler {
                target: "test"

                function state(): string {
                    return JSON.stringify({
                        page: widget.page, source: widget.source, query: widget.findText,
                        results: widget.results.map(row => row.id), error: widget.findError,
                        options: widget.options, busy: widget.working, addons: widget.addonResults.length,
                        instances: widget.runningModels.length, message: widget.feedback,
                        preview: widget.previewData, previewId: widget.previewId, compact: widget.compactPanel,
                        appearance: widget.appearance, samples: widget.history.samples.length,
                        events: widget.history.events, workspaces: widget.inventory.workspaces || []
                    })
                }

                // Send a real Qt pointer event to a visible control at its rendered position.
                function click(label: string): bool {
                    function visit(item) {
                        if (!item || !item.visible) return false
                        if ((item.clicked && item.text === label || item.placeholderText === label) && item.enabled) {
                            return events.mouseClick(item, item.width / 2, item.height / 2,
                                                     Qt.LeftButton, Qt.NoModifier, 5)
                        }
                        for (const child of item.children || []) if (visit(child)) return true
                        return false
                    }
                    for (const child of widget.data) {
                        if (child.owner === widget && child.contentItem) {
                            for (const content of child.contentItem) if (visit(content)) return true
                        }
                    }
                    return false
                }
            }
        }
    }
}
