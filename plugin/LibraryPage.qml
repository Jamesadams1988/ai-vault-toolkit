import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: page
    required property var vault
    readonly property bool detail: vault.modelDetail && !!vault.selected
    property string query: ""
    property string filter: "All"
    readonly property var filtered: vault.library.filter(m => {
        const matches = (m.name + " " + m.id).toLowerCase().includes(query.toLowerCase().trim())
        return matches && (filter !== "Running" || instancesFor(m.id).length > 0)
               && (filter !== "Needs fit check" || typeof m.budget_mib !== "number")
    })
    function instancesFor(id) { return vault.runningModels.filter(i => i.model === id) }
    function engineName(id) {
        const row = (vault.inventory.harnesses || []).find(engine => engine.id === id)
        return row ? row.name : id || ""
    }
    spacing: Theme.compact ? 6 : 11

    ModelDetail {
        visible: page.detail
        vault: page.vault
        Layout.fillWidth: true; Layout.fillHeight: true
    }
    ColumnLayout {
        visible: !page.detail
        Layout.fillWidth: true; Layout.fillHeight: true
        spacing: Theme.compact ? 6 : 10
        RowLayout {
            Layout.fillWidth: true
            ModelUi.Title { title: "Your local model library"; subtitle: vault.library.length + " downloaded  ·  " + vault.runningModels.length + " running instances" }
            VaultUi.Action { text: "Add model"; primary: true; onClicked: vault.go("find") }
        }
        ModelUi.Panel {
            ColumnLayout {
                anchors.fill: parent; spacing: 7
                RowLayout {
                    Layout.fillWidth: true
                    VaultUi.Section { Layout.fillWidth: true; text: "Current capacity" }
                    VaultUi.Hint {
                        readonly property var available: (vault.inventory.capacity || {}).available_mib
                        text: typeof available === "number" ? vault.gib(available) + " available" : "Available memory unknown"
                        color: Theme.cyan
                    }
                }
                CapacityGauge { vault: page.vault; compact: true; Layout.fillWidth: true }
            }
        }
        VaultUi.Scroller {
            id: scroll
            ColumnLayout {
                width: scroll.availableWidth; spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    VaultUi.Search {
                        Layout.fillWidth: true; placeholderText: "Search downloaded models"; Accessible.name: placeholderText
                        onTextEdited: page.query = text
                    }
                }
                Flow {
                    Layout.fillWidth: true; spacing: 5
                    Repeater {
                        model: ["All", "Running", "Needs fit check"]
                        VaultUi.Action { required property string modelData; text: modelData; selected: page.filter === modelData; onClicked: page.filter = modelData }
                    }
                }
                VaultUi.Hint {
                    visible: !page.filtered.length; Layout.fillWidth: true
                    text: vault.loadingStatus && !vault.library.length ? vault.t("reading") : !vault.library.length ? vault.t("emptyLibrary") : "No downloaded models match these filters."
                }
                VaultUi.Action { visible: !vault.library.length; text: vault.t("findHeading"); onClicked: vault.go("find") }
                Repeater {
                    model: page.filtered
                    ModelUi.Panel {
                        id: result
                        required property var modelData
                        readonly property var row: modelData
                        readonly property var active: page.instancesFor(row.id)
                        tint: vault.modelColor(row.id); highlighted: active.length > 0
                        ColumnLayout {
                            anchors.fill: parent; spacing: 6
                            RowLayout {
                                Layout.fillWidth: true; spacing: 10
                                ModelUi.Badge { label: Format.badge(result.row.name, result.row.kind); tint: result.tint }
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    VaultUi.Label { text: result.row.name; font.weight: Font.DemiBold; Layout.fillWidth: true; maximumLineCount: 2; elide: Text.ElideRight }
                                    VaultUi.Hint {
                                        text: [vault.kind(result.row.kind), (vault.size(result.row.total_bytes || result.row.bytes) || "Unknown size") + " on disk", page.engineName(result.row.engine)].filter(Boolean).join("  ·  ")
                                        Layout.fillWidth: true
                                    }
                                }
                                VaultUi.Hint {
                                    visible: page.width >= 720
                                    Layout.preferredWidth: 125
                                    text: typeof result.row.budget_mib === "number" ? vault.gib(result.row.budget_mib) + " budget" : "Needs fit check"
                                }
                                ModelUi.Chip {
                                    visible: page.width >= 600
                                    label: result.active.length ? result.active.length + " running" : "Downloaded"
                                    tint: result.active.length ? Theme.cyan : Theme.muted
                                }
                                VaultUi.Action { text: vault.t("manage"); onClicked: vault.manage(result.row.id) }
                            }
                            Repeater {
                                model: result.active
                                RowLayout {
                                    id: instanceRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    VaultUi.Hint {
                                        Layout.fillWidth: true
                                        text: [modelData.id, modelData.harness, modelData.ready ? "Ready" : "Starting"].filter(Boolean).join("  ·  ")
                                    }
                                    VaultUi.Action {
                                        visible: instanceRow.modelData.ready && !!instanceRow.modelData.harness
                                        text: vault.t("open"); enabled: !vault.working
                                        onClicked: vault.act(["open", instanceRow.modelData.harness, "--instance", instanceRow.modelData.id], vault.t("opening"))
                                    }
                                    VaultUi.Action {
                                        text: vault.t("stop"); enabled: !vault.working
                                        onClicked: vault.act(["stop", "--instance", instanceRow.modelData.id], vault.t("stopping"))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
