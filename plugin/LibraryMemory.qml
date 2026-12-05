import QtQuick
import QtQuick.Layouts
import "style"

ColumnLayout {
    id: memory
    required property var vault
    property var preview: null
    readonly property var cap: vault.inventory.capacity || {}
    property bool stacked: false
    readonly property bool horizontal: width >= 300 && !stacked
    readonly property string device: (vault.inventory.hardware || {}).device_name || ""
    spacing: 5
    Layout.fillWidth: true
    RowLayout {
        Layout.fillWidth: true
        VaultUi.Section {
            text: memory.preview ? "After loading  (preview)" : "Memory budgets"
            font.pixelSize: 16
            Layout.fillWidth: true
        }
        VaultUi.Hint {
            text: memory.device
            visible: memory.horizontal
            maximumLineCount: 1
            Layout.maximumWidth: 125
            elide: Text.ElideRight
        }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: memory.horizontal ? 2 : 1
        columnSpacing: 9
        rowSpacing: 4
        CapacityGauge {
            id: gauge
            vault: memory.vault
            preview: memory.preview
            compact: false
            showLegend: false
            cylinderHeight: memory.stacked ? 258 : (Theme.compact ? 196 : 230)
            Layout.fillWidth: true
            Layout.preferredWidth: 1.1
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 0.85
            Layout.alignment: Qt.AlignVCenter
            spacing: 5
            VaultUi.Hint {
                text: "Total capacity"
            }
            VaultUi.Section {
                text: memory.vault.formatMemory(memory.cap.total_mib)
                font.pixelSize: 16
            }
            VaultUi.Rule {}
            Repeater {
                model: gauge.parts.filter(p => p.role === "model" || p.role === "other" || p.role === "preview")
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 5
                    Rectangle {
                        width: 13
                        height: 8
                        radius: 2
                        color: modelData.tint
                        border.color: Qt.lighter(color, 1.3)
                    }
                    VaultUi.Hint {
                        text: (modelData.role === "preview" && gauge.short ? "Preview inside limit" : modelData.label) + " · " + memory.vault.formatMemory(modelData.size)
                        Layout.fillWidth: true
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }
            VaultUi.Rule {}
            VaultUi.Hint {
                text: "Protected headroom"
            }
            VaultUi.Section {
                text: memory.vault.formatMemory(memory.cap.reserve_mib)
            }
            ModelUi.Chip {
                label: memory.preview && memory.preview.state === "conflict" ? (typeof memory.preview.shortfall_mib === "number" ? memory.vault.formatMemory(memory.preview.shortfall_mib) + " short" : "Needs more capacity") : memory.vault.formatMemory(memory.preview && memory.preview.state === "fits" ? memory.preview.remaining_mib : memory.cap.available_mib) + " available"
                tint: memory.preview && memory.preview.state === "conflict" ? Theme.red : Theme.cyan
            }
        }
    }
}
