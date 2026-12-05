import QtQuick
import QtQuick.Layouts
import "style"

SettingsBox {
    id: panel
    required property var vault
    required property string section
    readonly property var store: vault.inventory.storage || {}
    readonly property var hardware: vault.inventory.hardware || {}
    readonly property var capacity: vault.inventory.capacity || {}
    property string expanded: ""
    property bool installedOnly: false
    title: section
    subtitle: section === "Hardware" ? "Memory reported by your computer." :
        section === "Harnesses" ? "Inspect a tool to see what it runs, where to get it and what to expect." :
        section === "Storage" ? "Choose where new downloads go and connect existing model folders." :
        "Choose a local model to explain benchmark results after an optimization."
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.section === "Hardware"
        VaultUi.Section { text: panel.hardware.device_name || "Device name unavailable"; Layout.fillWidth: true }
        VaultUi.Hint { text: panel.vault.memoryExplanation(); Layout.fillWidth: true }
        VaultUi.Rule {}
        Repeater {
            model: [["Available",panel.capacity.available_mib],["Model budgets",panel.capacity.budget_mib],["Protected headroom",panel.capacity.reserve_mib],["Observed usage",panel.capacity.used_mib]]
            VaultUi.Label { required property var modelData; text: modelData[0] + "  ·  " + panel.vault.formatMemory(modelData[1]); Layout.fillWidth: true }
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: panel.section === "Storage"
        VaultUi.Section { text: "New downloads" }
        VaultUi.Label { Layout.fillWidth: true; text: panel.store.download_path || "Folder unavailable" }
        VaultUi.Hint { Layout.fillWidth: true; text: typeof panel.store.disk_free_bytes === "number" ? panel.vault.size(panel.store.disk_free_bytes) + " free on this drive" : "Free space unavailable" }
        VaultUi.Search { id: downloads; placeholderText: "New download folder"; Layout.fillWidth: true; maximumLength: 4096 }
        VaultUi.Action { text: "Set download folder"; enabled: downloads.text.trim().length > 0 && !panel.vault.working; onClicked: panel.vault.act(["storage","set-downloads",downloads.text.trim()],"Updating download folder…") }
        VaultUi.Rule {}
        VaultUi.Section { text: "Connected model folders" }
        Repeater {
            model: panel.store.libraries || []
            VaultUi.Label { required property var modelData; Layout.fillWidth: true; text: (modelData.online ? "Online" : "Offline") + "  ·  " + modelData.models + " models  ·  " + modelData.path }
        }
        VaultUi.Search { id: libraryPath; placeholderText: "Existing model folder"; Layout.fillWidth: true; maximumLength: 4096 }
        RowLayout {
            VaultUi.Action { text: "Connect folder"; enabled: !!libraryPath.text.trim() && !panel.vault.working; onClicked: panel.vault.act(["storage","add-library",libraryPath.text.trim()],"Scanning the model folder…") }
            VaultUi.Action { text: "Rescan folders"; enabled: !panel.vault.working; onClicked: panel.vault.act(["storage","rescan"],"Checking connected folders…") }
        }
        VaultUi.Rule {}
        VaultUi.Section { text: "Temporary files" }
        VaultUi.Hint { Layout.fillWidth: true; text: "After an instance stops, clear its Vault-managed scratch folder. Model weights, downloads and saved recipes stay available." }
        VaultUi.Action { text: panel.store.cleanup_on_unload ? "Cleanup on unload · On" : "Cleanup on unload · Off"; selected: !!panel.store.cleanup_on_unload; enabled: !panel.vault.working; onClicked: panel.vault.act(["storage","cleanup-on-unload",panel.store.cleanup_on_unload ? "off" : "on"],"Saving cleanup preference…") }
    }
    ColumnLayout {
        visible: panel.section === "Harnesses"
        Layout.fillWidth: true
        VaultUi.Hint { visible: !panel.vault.harnessDirectory.length; text: panel.vault.harnessError || "Reading the harness directory…" }
        RowLayout {
            Layout.fillWidth: true
            VaultUi.Search { id: harnessQuery; placeholderText: "Search harnesses"; Layout.fillWidth: true }
            VaultUi.Action { text: "Installed only"; selected: panel.installedOnly; onClicked: panel.installedOnly = !panel.installedOnly }
        }
        Repeater {
            model: panel.vault.harnessDirectory.filter(h => (!panel.installedOnly || h.installed) && (h.name + " " + h.role + " " + h.description).toLowerCase().includes(harnessQuery.text.trim().toLowerCase()))
            ColumnLayout {
                required property var modelData
                id: harness
                readonly property bool open: panel.expanded === modelData.id
                Layout.fillWidth: true
                spacing: 3
                RowLayout {
                    Layout.fillWidth: true
                    VaultUi.Action { text: harness.modelData.name; selected: harness.open; onClicked: panel.expanded = harness.open ? "" : harness.modelData.id }
                    VaultUi.Hint { Layout.fillWidth: true; text: harness.modelData.role + "  ·  " + (harness.modelData.installed ? "Installed" : "Available from project") + (harness.modelData.integrated ? "" : "  ·  External tool") }
                }
                VaultUi.Label { Layout.fillWidth: true; text: harness.modelData.description }
                ColumnLayout {
                    visible: harness.open
                    Layout.fillWidth: true
                    VaultUi.Hint { Layout.fillWidth: true; text: "Strength  ·  " + harness.modelData.strength }
                    VaultUi.Hint { Layout.fillWidth: true; text: "Trade-off  ·  " + harness.modelData.tradeoff }
                    VaultUi.Hint { Layout.fillWidth: true; visible: !!harness.modelData.review; text: "Community report  ·  " + harness.modelData.review }
                    RowLayout {
                        VaultUi.Action { visible: !!harness.modelData.url; text: "Project and installation"; glyph: "external"; onClicked: Qt.openUrlExternally(harness.modelData.url) }
                        VaultUi.Action { visible: !!harness.modelData.discussion; text: "Read user report"; onClicked: Qt.openUrlExternally(harness.modelData.discussion) }
                    }
                }
                VaultUi.Rule {}
            }
        }
    }
    ColumnLayout {
        visible: panel.section === "Default LLM"
        Layout.fillWidth: true
        VaultUi.Section { text: panel.vault.advisor.model || "No advisor selected"; Layout.fillWidth: true }
        VaultUi.Hint { text: panel.vault.advisor.endpoint || "The benchmark runner measures each trial. The optional advisor reads the measurements and writes a summary."; Layout.fillWidth: true }
        Repeater {
            model: panel.vault.runningModels.filter(r => r.ready && ["llama","ollama","strata","llama-inkling"].includes(r.harness))
            VaultUi.Action {
                required property var modelData
                text: "Use " + (modelData.api_model || modelData.model)
                onClicked: { endpoint.text = "http://127.0.0.1:" + modelData.port + "/v1"; modelId.text = modelData.api_model || modelData.model }
            }
        }
        VaultUi.Search { id: endpoint; placeholderText: "Local API address"; text: panel.vault.advisor.endpoint || ""; Layout.fillWidth: true }
        VaultUi.Search { id: modelId; placeholderText: "Model ID"; text: panel.vault.advisor.model || ""; Layout.fillWidth: true }
        RowLayout {
            VaultUi.Action { text: "Save default LLM"; primary: true; enabled: !!endpoint.text.trim() && !!modelId.text.trim() && !panel.vault.working; onClicked: panel.vault.act(["advisor","--endpoint",endpoint.text.trim(),"--model",modelId.text.trim()],"Saving local advisor…") }
            VaultUi.Action { text: "Turn off"; visible: !!panel.vault.advisor.model; enabled: !panel.vault.working; onClicked: panel.vault.act(["advisor","--off"],"Turning off the advisor…") }
        }
        VaultUi.Action { text: "View last optimization"; onClicked: panel.vault.showLastOptimization() }
    }
}
