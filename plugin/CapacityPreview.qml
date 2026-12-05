import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelFormat.js" as Format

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
    property bool showingConflict: false
    onShowingConflictChanged: review = false
    onPChanged: if (!conflict) showingConflict = false
    readonly property var recipes: Format.uniqueRecipes(model.load_profiles, vault.previewProfile || p.profile)
    readonly property var selected: recipes.find(c => c.profile.id === (vault.previewProfile || p.profile) && c.engine === (p.engine || vault.previewEngine)) || recipes[0] || {}
    spacing: 5
    visible: !!vault.previewId
    CapacityCard {
        Layout.fillWidth: true
        title: "Launch recipe"
        icon: "memory"
        VaultUi.Section {
            Layout.fillWidth: true
            text: card.model.name || vault.previewId
            color: vault.modelColor(vault.previewId)
            font.pixelSize: 16
        }
        VaultUi.Hint {
            visible: card.recipes.length > 1
            Layout.fillWidth: true
            text: card.recipes.length + " measured recipes"
        }
        ListView {
            id: recipeList
            Layout.fillWidth: true
            implicitHeight: Math.min(contentHeight, 166)
            spacing: 3; clip: true
            Controls.ScrollBar.vertical: Controls.ScrollBar {policy: recipeList.contentHeight > recipeList.height ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff}
            visible: count > 0
            // Keep scroll position when telemetry refreshes the same list of recipes.
            model: card.recipes.length
            delegate: Item {
                id: recipeRow
                required property int index
                readonly property var modelData: card.recipes[index] || {}
                readonly property var profile: modelData.profile || {}
                readonly property bool picked: card.selected.engine === modelData.engine && card.selected.profile?.id === profile.id
                readonly property var estimate: modelData.preview || {}
                width: Math.max(1, recipeList.width - (recipeList.contentHeight > recipeList.height ? 8 : 0))
                implicitHeight: recipeInfo.implicitHeight + 8
                Accessible.role: Accessible.RadioButton
                Accessible.name: recipeTitle.text + " " + recipeFacts.text
                Accessible.checked: picked
                activeFocusOnTab: true
                objectName: "recipeChoice-" + modelData.engine + "-" + profile.id
                function pick() { vault.previewModel(card.model.id, modelData.engine, profile.id) }
                Accessible.onPressAction: pick()
                Keys.onSpacePressed: pick()
                Keys.onReturnPressed: pick()
                Surface {anchors.fill: parent; radius: 5; tint: recipeRow.picked || recipeRow.activeFocus ? Theme.accent : Theme.line; emphasis: recipeRow.picked ? .9 : .25; neutral: !recipeRow.picked}
                ColumnLayout {
                    id: recipeInfo
                    anchors {left: parent.left; right: parent.right; top: parent.top; leftMargin: 7; rightMargin: 7; topMargin: 4}
                    spacing: 1
                    VaultUi.Section {
                        id: recipeTitle
                        Layout.fillWidth: true; font.pixelSize: 12
                        text: (recipeRow.picked ? "●  " : "○  ") + (recipeRow.modelData.engine === "llama" ? "llama.cpp" : recipeRow.modelData.engine) +
                              "   " + (Format.sessionFacts(recipeRow.profile, card.model.kind) || Format.trialTitle(recipeRow.profile))
                    }
                    VaultUi.Hint {
                        id: recipeFacts
                        Layout.fillWidth: true; font.pixelSize: 11
                        text: [vault.formatMemory(recipeRow.estimate.required_mib ?? recipeRow.profile.gpu_required_mib) + (card.cap.pool === "gpu" ? " VRAM" : " memory"),
                            card.model.kind === "text" || card.model.kind === "computer-use" ? Format.measuredSpeed(recipeRow.profile, recipeRow.modelData.measurement) : Format.testedDuration(recipeRow.profile, recipeRow.modelData.measurement),
                            recipeRow.profile.cache ? String(recipeRow.profile.cache).toUpperCase() + " cache" : ""].filter(Boolean).join("  ·  ")
                    }
                }
                TapHandler {onTapped: recipeRow.pick()}
            }
        }
        VaultUi.Hint {
            visible: card.recipes.length === 0
            Layout.fillWidth: true
            text: card.model.ready ? "No measured recipe available." : (card.model.enable_reason || card.model.library_reason || card.model.library_state || "Model files unavailable.")
        }
        VaultUi.Hint {
            Layout.fillWidth: true
            text: vault.previewBusy ? "Checking current capacity…" : card.fits ? vault.formatMemory(card.p.available_mib) + " available now  →  " + vault.formatMemory(card.p.remaining_mib) + " after launch" :
                  card.conflict ? "Needs " + vault.formatMemory(card.deficit) + " more " + (card.hostLimit ? "system RAM" : "memory") : card.p.reason || "Fit check needed"
            color: card.conflict ? Theme.red : card.fits ? Theme.cyan : Theme.amber
        }
        Flow {
            Layout.fillWidth: true; spacing: 4
            VaultUi.Action {
                visible: card.model.can_enable === true; text: "Enable in Vault"; primary: true
                enabled: !vault.working; onClicked: vault.enableLocal(card.model.id)
            }
            VaultUi.Action {
                visible: card.fits; objectName: "capacityLoad"; text: "Launch instance"; primary: true
                enabled: card.model.ready === true && !vault.previewBusy && !vault.working && !vault.statusError
                onClicked: vault.loadPreview()
            }
            VaultUi.Action {
                visible: card.conflict; text: "Review capacity conflict"; objectName: "reviewCapacityConflict"; tint: Theme.red; selected: true
                onClicked: card.showingConflict = true
            }
            VaultUi.Action {
                text: card.model.ready === false ? "View files" : card.fits ? "Model details" : "Configure or optimize"
                enabled: !vault.working && !!card.model.id
                onClicked: vault.manage(vault.previewId)
            }
            VaultUi.Action {visible: card.conflict; text: "Find a smaller model"; onClicked: vault.go("find")}
            VaultUi.Action {text: "Clear"; quiet: true; onClicked: vault.clearPreview()}
        }
    }
}
