import QtQuick
import QtQuick.Layouts
import "style"

CapacityCard {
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
    edge: Qt.alpha(tint, 0.58 + Theme.glow * 0.32)
    inside: Qt.tint(Theme.panel, Qt.alpha(tint, conflict ? 0.09 : 0.045))
    visible: !!vault.previewId

    RowLayout {
        Layout.fillWidth: true
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            VaultUi.Hint { text: "LOAD PREVIEW"; font.letterSpacing: 1.2; color: card.tint }
            VaultUi.Label {
                Layout.fillWidth: true
                text: vault.previewBusy ? "Checking available memory…" : card.conflict ?
                    (card.deficit ? "Needs " + vault.gib(card.deficit) + " more " + (card.hostLimit ? "system RAM" : "memory") : "More capacity needed") :
                    card.fits ? "Fits with your current models" : "Fit check needed"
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
        VaultUi.Hint { text: "Before   " + vault.gib(card.p.available_mib) + " available" }
        VaultUi.Hint { text: "Model budget   " + vault.gib(card.p.required_mib) }
        VaultUi.Label {
            visible: card.fits
            text: "After   " + vault.gib(card.p.remaining_mib) + " available"
            color: Theme.cyan; font.pixelSize: 13; font.weight: Font.DemiBold
        }
    }
    RowLayout {
        visible: card.cap.pool !== "host" && typeof card.p.host_required_mib === "number" && card.p.host_required_mib > 0
        Layout.fillWidth: true
        VaultUi.Hint {
            Layout.fillWidth: true
            text: "System RAM   " + vault.gib(card.p.host_required_mib) + " required  ·  " + vault.gib(card.p.host_available_mib) + " available"
            color: card.hostLimit ? Theme.red : Theme.muted
        }
    }
    GridLayout {
        visible: !vault.previewBusy && (card.fits || card.conflict) && card.cap.total_mib > 0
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
            visible: card.conflict && card.candidates.length > 0
            objectName: "reviewUnloads"; text: card.review ? "Hide running models" : "Review models to unload"
            primary: visible; onClicked: card.review = !card.review
        }
        VaultUi.Action {
            text: card.fits ? "Configure model" : "Configure or optimize"
            enabled: !vault.working && !!card.model.ready
            onClicked: vault.manage(vault.previewId)
        }
        VaultUi.Action { visible: card.conflict; text: "Find a smaller model"; onClicked: vault.go("find") }
        VaultUi.Action { visible: !card.fits; text: "Check again"; enabled: !vault.previewBusy && !vault.working; onClicked: vault.previewModel(vault.previewId, vault.previewEngine, card.p.profile || "") }
    }
    VaultUi.Hint { visible: card.review && card.conflict; text: "Unload a running instance, then review the updated fit."; Layout.fillWidth: true }
    Repeater {
        model: card.review && card.conflict ? card.candidates : []
        RowLayout {
            required property var modelData
            readonly property var instance: modelData.instance
            Layout.fillWidth: true
            VaultUi.Label { Layout.fillWidth: true; text: instance.id + "   ·   " + vault.gib(modelData.amount) + " budget"; color: vault.modelColor(instance.model) }
            VaultUi.Action {
                text: "Unload"; enabled: !vault.working
                onClicked: vault.act(["stop", "--instance", instance.id], "Unloading " + instance.id + "…")
            }
        }
    }
    Flow {
        visible: card.conflict && card.smaller.length > 0
        Layout.fillWidth: true; spacing: 6
        Repeater {
            model: card.conflict ? card.smaller : []
            VaultUi.Action {
                required property var modelData
                text: "Try " + modelData.engine + " · " + modelData.profile.id; enabled: !vault.working && !vault.previewBusy
                onClicked: vault.previewModel(vault.previewId, modelData.engine, modelData.profile.id)
            }
        }
    }
}
