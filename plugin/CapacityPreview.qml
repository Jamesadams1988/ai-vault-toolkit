import QtQuick
import QtQuick.Layouts
import "style"

ColumnLayout {
    id: card
    required property var vault
    property bool review: false
    readonly property var cap: vault.inventory.capacity || ({})
    readonly property var p: vault.previewData || ({})
    readonly property var model: (vault.inventory.models || []).find(m => m.id === vault.previewId) || ({})
    readonly property bool conflict: p.state === "conflict"
    readonly property bool fits: p.state === "fits"
    readonly property bool hostLimit: conflict && p.limiting_pool === "host" && cap.pool !== "host"
    readonly property real deficit: hostLimit && typeof p.host_shortfall_mib === "number" ? p.host_shortfall_mib : (p.shortfall_mib || 0)
    readonly property color tint: conflict ? Theme.red : fits ? Theme.cyan : Theme.amber
    readonly property var smaller: (model.load_profiles || []).filter(choice => {
        const row = choice.profile || {}
        if (!row.id || row.id === p.profile && choice.engine === p.engine) return false
        const projection = choice.preview || {}
        const host = projection.host_required_mib
        const gpu = projection.gpu_required_mib
        if (p.limiting_pool === "host")
            return typeof host === "number" && typeof p.host_required_mib === "number" && host < p.host_required_mib
        return typeof gpu === "number" && typeof p.gpu_required_mib === "number" && gpu < p.gpu_required_mib
    })
    readonly property var candidates: {
        if (!conflict || !deficit) return []
        const running = vault.runningModels.map(i => {
            const band = (cap.bands || []).find(b => b.instance === i.id)
            const profile = i.profile || {}
            let amount = band ? band.mib : 0
            if (hostLimit && cap.pool === "gpu") amount = profile.host_required_bytes / 1048576
            if (cap.pool === "shared" && p.limiting_pool === "gpu") amount = profile.gpu_required_mib
            return {instance: i, amount: amount}
        }).filter(row => row.amount > 0).sort((a,b) => b.amount-a.amount)
        let sum = 0
        return running.filter(row => {
            if (sum >= deficit) return false
            sum += row.amount
            return true
        })
    }
    onModelChanged: if (!model.id) review = false
    onConflictChanged: if (!conflict) review = false
    visible:!!vault.previewId
    spacing:0
    CapacityConflict {visible:card.conflict;stateCard:card;Layout.fillWidth:true}
    CapacityCard {
        visible:!card.conflict;Layout.fillWidth:true;illuminated:true;edge:card.tint
    RowLayout {
        Layout.fillWidth: true
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            VaultUi.Hint { text: "LOAD PREVIEW"; font.letterSpacing: 1.2; color: card.tint }
            VaultUi.Label {
                Layout.fillWidth: true
                text: vault.previewBusy ? "Checking available memory…" : card.fits ? "Fits with your current models" : "Fit check needed"
                font.pixelSize: Theme.compact ? 17 : 20
                font.weight: Font.DemiBold
            }
        }
        VaultUi.Action { text: "Close"; quiet: true; onClicked: vault.clearPreview() }
    }
    VaultUi.Label { Layout.fillWidth: true; text: card.model.name || vault.previewId; color: vault.modelColor(vault.previewId); font.weight: Font.DemiBold }
    GridLayout {
        Layout.fillWidth: true
        columns: card.width > 660 ? 3 : 1
        rowSpacing: 4
        columnSpacing: 22
        VaultUi.Hint { text: "Before   " + vault.formatMemory(card.p.available_mib) + " available" }
        VaultUi.Hint { text: "Model budget   " + vault.formatMemory(card.p.required_mib) }
        VaultUi.Label {
            visible: card.fits
            text: "After   " + vault.formatMemory(card.p.remaining_mib) + " available"
            color: Theme.cyan; font.pixelSize: 13; font.weight: Font.DemiBold
        }
    }
    RowLayout {
        visible: card.cap.pool !== "host" && typeof card.p.host_required_mib === "number" && card.p.host_required_mib > 0
        Layout.fillWidth: true
        VaultUi.Hint {
            Layout.fillWidth: true
            text: "System RAM   " + vault.formatMemory(card.p.host_required_mib) + " required  ·  " + vault.formatMemory(card.p.host_available_mib) + " available"
            color: card.hostLimit ? Theme.red : Theme.muted
        }
    }
    GridLayout {
        visible: !vault.previewBusy && card.fits && card.cap.total_mib > 0
        Layout.fillWidth: true; columns: 2; columnSpacing: 12; rowSpacing: 5
        VaultUi.Hint { text: "Current" }
        CapacityGauge { vault: card.vault; compact: true; Layout.fillWidth: true }
        VaultUi.Hint { text: "Proposed" }
        CapacityGauge { vault: card.vault; compact: true; preview: card.p; Layout.fillWidth: true }
    }
    VaultUi.Hint { visible: !!card.p.reason; Layout.fillWidth: true; text: card.p.reason || "" }
    Flow {
        Layout.fillWidth: true
        spacing: 6
        VaultUi.Action {
            visible: card.fits
            objectName: "capacityLoad"; text: "Load model"; primary: true
            enabled: !vault.previewBusy && !vault.working && !vault.statusError
            onClicked: vault.loadPreview()
        }
        VaultUi.Action {
            text: card.fits ? "Configure model" : "Configure or optimize"
            enabled: !vault.working && !!card.model.ready
            onClicked: vault.manage(vault.previewId)
        }
        VaultUi.Action { visible: !card.fits; text: "Check again"; enabled: !vault.previewBusy && !vault.working; onClicked: vault.previewModel(vault.previewId, vault.previewEngine, card.p.profile || "") }
    }
    }
}
