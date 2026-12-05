import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: page
    required property var vault
    property bool picking: false
    property string selectedKey: ""
    readonly property bool wide: width >= 760
    readonly property var saved: vault.options.adapters || []
    readonly property var selectedSaved: saved.find(a => key(a) === selectedKey)
    readonly property var remote: vault.addonResults.find(a => key(a) === selectedKey)
    readonly property var candidate: selectedSaved || remote || saved.find(a => a.selected) || saved[0] || vault.addonResults[0] || null
    readonly property bool isLocal: !!candidate && saved.some(a => key(a) === key(candidate))
    readonly property bool canAttach: !!candidate && isLocal && !candidate.selected && candidate.verified !== false && !vault.working
    readonly property bool canTune: (vault.options.engines || []).some(e => e.id === "llama" && e.can_optimize)
    readonly property var adapterEngine: (vault.options.engines || []).find(e => e.id === "llama") || {}
    readonly property var activeProfile: (adapterEngine.recipe || {}).profile || {}
    readonly property var base: vault.selected || {}
    property string currentBase: vault.selectedId
    onCurrentBaseChanged: { selectedKey = ""; picking = false }
    spacing: Theme.compact ? 6 : 11

    function key(row) { return row.repo && row.file ? row.repo + "/" + row.file + "@" + (row.revision || "") : row.id || row.filename }
    function selectAdapter(row) { selectedKey = key(row) }
    function download(row) { vault.act(["add-adapter", vault.selectedId].concat(vault.assetArgs(row)), vault.t("downloading").arg(row.name || row.repo)) }

    ModelUi.Title { title: "Customize a model with an adapter"; subtitle: "Find a LoRA for your base model and measure the combination before loading." }
    RowLayout {
        Layout.fillWidth: true
        ModelUi.Badge { visible: !!vault.selected; label: Format.badge(page.base.name, page.base.kind); tint: vault.modelColor(vault.selectedId) }
        ColumnLayout {
            Layout.fillWidth: true; spacing: 2
            VaultUi.Hint { text: "Base model" }
            VaultUi.Label { Layout.fillWidth: true; text: page.base.name || vault.t("noBase"); font.bold: true }
        }
        VaultUi.Action { visible: !!vault.library.length; text: vault.t(page.picking ? "cancel" : "changeModel"); onClicked: page.picking = !page.picking }
        VaultUi.Action { visible: !vault.library.length; text: vault.t("findHeading"); onClicked: vault.go("find") }
    }
    VaultUi.Scroller {
        id: scroll
        ColumnLayout {
            width: scroll.availableWidth; spacing: 10
            ModelUi.Panel {
                visible: page.picking
                ColumnLayout {
                    anchors.fill: parent; spacing: 4
                    Repeater {
                        model: vault.library
                        VaultUi.Action {
                            required property var modelData
                            text: modelData.name; selected: vault.selectedId === modelData.id
                            onClicked: { vault.chooseModel(modelData.id); page.picking = false }
                        }
                    }
                }
            }
            VaultUi.Hint {
                Layout.fillWidth: true
                visible: !!vault.selected && !page.picking && (vault.loadingOptions || !!vault.optionsError || !vault.options.adapters_supported)
                text: vault.loadingOptions ? vault.t("readingOptions") : vault.optionsError || vault.options.adapters_reason || vault.t("unsupported")
            }
            VaultUi.Action { visible: !!vault.optionsError; text: vault.t("retry"); onClicked: vault.loadOptions() }
            GridLayout {
                visible: !page.picking && !!vault.selected && !!vault.options.adapters_supported
                columns: page.wide ? 2 : 1; columnSpacing: 12; rowSpacing: 10; Layout.fillWidth: true
                ColumnLayout {
                    Layout.preferredWidth: page.wide ? 1 : -1; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    ModelUi.Panel {
                        ColumnLayout {
                            anchors.fill: parent; spacing: 8
                            VaultUi.Section { text: "Adapter browser" }
                            VaultUi.Hint { text: vault.t("hubAddons") }
                            RowLayout {
                                Layout.fillWidth: true
                                VaultUi.Search {
                                    Layout.fillWidth: true
                                    text: vault.addonText; placeholderText: vault.t("adapterQuery"); Accessible.name: placeholderText
                                    onTextEdited: { vault.addonText = text; vault.browsed = false; vault.addonResults = []; vault.addonError = "" }
                                    onAccepted: vault.browseAddons()
                                }
                                VaultUi.Action { text: vault.t("search"); primary: true; onClicked: vault.browseAddons() }
                            }
                            VaultUi.Hint {
                                visible: vault.loadingAddons || !!vault.addonError || (vault.browsed && !vault.addonResults.length)
                                Layout.fillWidth: true
                                text: vault.loadingAddons ? vault.t("searching") : vault.addonError || vault.t("noAddons")
                            }
                            Repeater {
                                model: vault.addonResults
                                ColumnLayout {
                                    id: remoteRow
                                    required property var modelData
                                    Layout.fillWidth: true; spacing: 4
                                    VaultUi.Rule {}
                                    VaultUi.Label {
                                        Layout.fillWidth: true; text: remoteRow.modelData.name || remoteRow.modelData.repo
                                        maximumLineCount: 2; elide: Text.ElideMiddle; font.weight: Font.DemiBold
                                    }
                                    VaultUi.Hint { Layout.fillWidth: true; text: remoteRow.modelData.repo || ""; maximumLineCount: 2; elide: Text.ElideMiddle }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 5
                                        VaultUi.Action { text: "Inspect"; selected: !!page.candidate && page.key(page.candidate) === page.key(remoteRow.modelData); onClicked: page.selectAdapter(remoteRow.modelData) }
                                        VaultUi.Action {
                                            text: vault.t("download"); enabled: !vault.working && remoteRow.modelData.downloadable !== false
                                            onClicked: { page.selectAdapter(remoteRow.modelData); page.download(remoteRow.modelData) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    ModelUi.Panel {
                        ColumnLayout {
                            anchors.fill: parent; spacing: 8
                            VaultUi.Section { text: vault.t("savedAddons") }
                            VaultUi.Hint { visible: !page.saved.length; text: vault.t("noSaved"); Layout.fillWidth: true }
                            Repeater {
                                model: page.saved
                                ColumnLayout {
                                    id: savedRow
                                    required property var modelData
                                    Layout.fillWidth: true; spacing: 4
                                    VaultUi.Label { text: modelData.name || modelData.id; Layout.fillWidth: true; maximumLineCount: 2; elide: Text.ElideMiddle }
                                    VaultUi.Hint { text: modelData.verified === false ? vault.t("verifyAgain") : modelData.selected ? vault.t("attached") : vault.t("saved"); Layout.fillWidth: true }
                                    Flow {
                                        Layout.fillWidth: true; spacing: 5
                                        VaultUi.Action { text: "Inspect"; selected: !!page.candidate && page.key(page.candidate) === page.key(savedRow.modelData); onClicked: page.selectAdapter(savedRow.modelData) }
                                        VaultUi.Action {
                                            enabled: !vault.working && (savedRow.modelData.selected || savedRow.modelData.verified !== false)
                                            text: vault.t(savedRow.modelData.selected ? "detach" : "attach")
                                            onClicked: {
                                                page.selectAdapter(savedRow.modelData)
                                                vault.act(["use-adapter", vault.selectedId, savedRow.modelData.selected ? "--none" : savedRow.modelData.id], vault.t("updating"))
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                ModelUi.Panel {
                    Layout.preferredWidth: page.wide ? 1 : -1; Layout.alignment: Qt.AlignTop
                    highlighted: true; tint: vault.modelColor(vault.selectedId)
                    ColumnLayout {
                        anchors.fill: parent; spacing: 9
                        VaultUi.Section { text: "Compatibility" }
                        VaultUi.Label {
                            Layout.fillWidth: true
                            text: page.candidate ? page.candidate.name || page.candidate.file || page.candidate.id : "Select an adapter"
                            font.weight: Font.DemiBold; maximumLineCount: 3; elide: Text.ElideMiddle
                        }
                        ModelUi.Chip {
                            label: !page.candidate ? "Awaiting selection" : page.candidate.verified === false ? "Verification needed" : page.isLocal ? vault.t(page.candidate.selected ? "attached" : "saved") : "Compatible result"
                            tint: !page.candidate || page.candidate.verified === false ? Theme.amber : Theme.cyan
                        }
                        VaultUi.Rule {}
                        ModelUi.Fact { label: "Declared base"; value: (page.candidate || {}).base || (page.candidate || {}).base_model || "Unknown" }
                        ModelUi.Fact { label: "Engine"; value: "llama.cpp" }
                        ModelUi.Fact { label: "Source format"; value: String((page.candidate || {}).source_format || (page.candidate || {}).format || "Unknown").toUpperCase() }
                        ModelUi.Fact { label: "Revision"; value: String((page.candidate || {}).revision || "").slice(0, 12) || "Unknown" }
                        ModelUi.Fact { label: "Download size"; value: vault.size((page.candidate || {}).bytes || (page.candidate || {}).size) || "Unknown" }
                        VaultUi.Rule {}
                        VaultUi.Section { text: "Memory budgets" }
                        CapacityGauge { vault: page.vault; compact: true; Layout.fillWidth: true }
                        ModelUi.Fact {
                            visible: !!page.candidate
                            label: "Model + adapter GPU budget"
                            value: page.candidate && page.candidate.selected && typeof page.activeProfile.gpu_required_mib === "number"
                                   ? vault.gib(page.activeProfile.gpu_required_mib) : "Needs fit check"
                        }
                        VaultUi.Hint {
                            Layout.fillWidth: true
                            text: (page.candidate || {}).reason || (page.candidate ? "The saved recipe depends on the selected adapter. Auto optimize measures its runtime budget." : "Choose a compatible result or a saved add-on to inspect its requirements.")
                        }
                        VaultUi.Action {
                            visible: page.isLocal && page.canTune
                            text: (page.candidate || {}).selected ? vault.t("optimize") : "Attach and optimize"
                            primary: true
                            enabled: !vault.working && (page.canAttach || !!(page.candidate || {}).selected)
                            onClicked: {
                                if (page.candidate.selected)
                                    vault.act(["optimize", vault.selectedId, "--engine", "llama"], vault.t("optimizing"))
                                else
                                    vault.attachAndOptimize(vault.selectedId, page.candidate.id)
                            }
                        }
                    }
                }
            }
        }
    }
}
