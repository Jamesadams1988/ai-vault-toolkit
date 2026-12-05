import QtQuick
import QtQuick.Layouts
import "style"

ColumnLayout {
    id: memory
    required property var vault
    property var preview: null
    property bool stacked: false
    readonly property var cap: vault.inventory.capacity || {}
    spacing: 4
    Layout.fillWidth: true
    VaultUi.Section {
        Layout.fillWidth: true
        text: memory.preview ? "Capacity after launch" : "Memory budgets"
    }
    VaultUi.Hint {
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: [(memory.vault.inventory.hardware || {}).device_name, memory.vault.formatMemory(memory.cap.total_mib) + " total"].filter(Boolean).join("  ·  ")
    }
    CapacityGauge {
        vault: memory.vault
        preview: memory.preview
        cylinderHeight: memory.stacked ? 180 : 146
        showLegend: true
        Layout.fillWidth: true
    }
    VaultUi.Hint {
        visible: !!memory.preview && memory.preview.state === "conflict"
        Layout.fillWidth: true
        text: memory.vault.formatMemory(memory.preview?.limiting_pool === "host" ? memory.preview?.host_shortfall_mib : memory.preview?.shortfall_mib) + " short"
        color: Theme.red
    }
}
