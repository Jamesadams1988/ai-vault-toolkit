import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

VaultUi.Scroller {
    id: page
    required property var vault
    readonly property var run: vault.optimizationRecord
    readonly property var result: run.result || {}
    readonly property bool pending: ["starting", "running"].includes(run.status)
    function metrics(sample) {
        if (!sample) return ""
        const items = []
        if (typeof sample.tokens_per_second === "number") items.push(sample.tokens_per_second.toFixed(1) + " tok/s")
        if (typeof sample.gpu_required_mib === "number") items.push(vault.formatMemory(sample.gpu_required_mib) + " GPU budget")
        return items.join("  ·  ")
    }
    ColumnLayout {
        width: page.availableWidth
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            VaultUi.Action { text: "Back"; onClicked: page.vault.goBack() }
            VaultUi.Heading { text: "Optimization"; Layout.fillWidth: true }
            Controls.BusyIndicator { running: page.pending; visible: running; implicitWidth: 24; implicitHeight: 24 }
        }
        VaultUi.Section {
            Layout.fillWidth: true
            text: page.run.model ? ((page.vault.library.find(m => m.id === page.run.model) || {}).name || page.run.model) + "  ·  " + (page.run.engine || "") + "  ·  " + (page.run.stage || page.run.status) : "No recorded optimization yet"
        }
        VaultUi.Hint { visible: !!(page.result.error || page.run.error); Layout.fillWidth: true; text: page.result.error || page.run.error || ""; color: Theme.red }
        GridLayout {
            Layout.fillWidth: true
            columns: page.availableWidth > 850 ? 2 : 1
            SettingsBox {
                title: "Benchmark steps"; symbol: "live"
                Layout.preferredWidth: 3; Layout.alignment: Qt.AlignTop
                Repeater {
                    model: page.run.events || []
                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 2
                        VaultUi.Section {
                            Layout.fillWidth: true
                            text: Qt.formatTime(new Date(parent.modelData.time * 1000), "hh:mm:ss") + "  ·  " + parent.modelData.stage
                        }
                        VaultUi.Label { Layout.fillWidth: true; text: parent.modelData.message }
                        VaultUi.Hint {
                            Layout.fillWidth: true
                            text: [parent.modelData.context ? parent.modelData.context + " tokens" : "", parent.modelData.sessions ? parent.modelData.sessions + " session(s)" : "", page.metrics(parent.modelData.measurement)].filter(Boolean).join("  ·  ")
                            visible: !!text
                        }
                        VaultUi.Rule {}
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.preferredWidth: 2; Layout.alignment: Qt.AlignTop
                SettingsBox {
                    title: "Saved recipes"; symbol: "save"
                    VaultUi.Hint { visible: !(page.result.recipes || []).length; text: page.pending ? "Waiting for a successful trial." : "No saved recipe from this run."; Layout.fillWidth: true }
                    Repeater {
                        model: page.result.recipes || []
                        VaultUi.Label {
                            required property var modelData
                            Layout.fillWidth: true
                            text: [modelData.engine, modelData.context ? modelData.context + " tokens" : "", page.metrics(modelData.measurement)].filter(Boolean).join("  ·  ")
                        }
                    }
                }
                SettingsBox {
                    title: "Advisor conversation"; symbol: "addons"
                    VaultUi.Hint {
                        Layout.fillWidth: true; visible: !(page.run.conversation || []).length
                        text: "The local benchmark runner tests each recipe. Choose a default LLM in Settings to get its explanation here after the trials."
                    }
                    Repeater {
                        model: page.run.conversation || []
                        ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            VaultUi.Section { Layout.fillWidth: true; text: parent.modelData.role === "user" ? "Prompt sent to advisor" : parent.modelData.model || "Advisor" }
                            VaultUi.Label { Layout.fillWidth: true; text: parent.modelData.text }
                            VaultUi.Rule {}
                        }
                    }
                }
            }
        }
    }
}
