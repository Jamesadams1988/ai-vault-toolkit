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
    readonly property var desktop: vault.desktopDefault || {}
    title: section
    subtitle: section === "Hardware" ? "Memory reported by your computer." :
        section === "Harnesses" ? "Inspect a tool to see what it runs, where to get it and what to expect." :
        section === "Storage" ? "Choose where new downloads go and connect existing model folders." :
        "Choose which model helps you plan and interpret optimization trials."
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
    HarnessBrowser {
        visible: panel.section === "Harnesses"
        vault: panel.vault
    }
    ColumnLayout {
        visible: panel.section === "Default LLM"
        Layout.fillWidth: true
        VaultUi.Section { text: "AI Vault advisor"; Layout.fillWidth:true }
        VaultUi.Label { Layout.fillWidth:true; text: panel.vault.advisor.source === "omarchy" ? "Using the Omarchy default · " + (panel.desktop.model || panel.desktop.name || "desktop agent") : panel.vault.advisor.model ? "Using " + panel.vault.advisor.model : "Benchmark runner only" }
        VaultUi.Hint { Layout.fillWidth:true; text: "The advisor sees the planned settings and measured results. Its prompts and replies appear alongside the trials." }
        VaultUi.Rule {}
        VaultUi.Section { text:"Omarchy default" }
        VaultUi.Label { Layout.fillWidth:true; text: [panel.desktop.name,panel.desktop.model || (panel.desktop.available ? "agent-selected model" : "")].filter(Boolean).join("  ·  ") || "No desktop default detected" }
        VaultUi.Hint { Layout.fillWidth:true; text:panel.desktop.available ? "Use the desktop agent’s signed-in provider for advice. The selected model and numeric trial settings go to that provider." : (panel.desktop.reason || "Reading the desktop configuration…") }
        VaultUi.Action {
            text:"Use Omarchy default"; enabled:!!panel.desktop.available && !panel.vault.working
            selected:panel.vault.advisor.source === "omarchy"
            onClicked:panel.vault.act(["advisor","--omarchy"],"Selecting the desktop default…")
        }
        VaultUi.Rule {}
        VaultUi.Section { text:"Local model endpoint" }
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
            VaultUi.Action { text: "Turn off"; visible: !!panel.vault.advisor.model || !!panel.vault.advisor.source; enabled: !panel.vault.working; onClicked: panel.vault.act(["advisor","--off"],"Turning off the advisor…") }
        }
        VaultUi.Action { text: "View last optimization"; onClicked: panel.vault.showLastOptimization() }
    }
}
