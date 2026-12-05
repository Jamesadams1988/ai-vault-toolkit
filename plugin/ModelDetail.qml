import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: detailPage
    required property var vault
    readonly property var model: vault.selected || {}
    readonly property var engine: vault.engine || {}
    readonly property var recipe: engine.recipe || {}
    readonly property var profile: recipe.profile || {}
    property string profileId: ""
    property bool pickingProfile: false
    readonly property var eligibleProfiles: (model.load_profiles || []).filter(entry => entry.engine === vault.engineId)
    readonly property var choice: eligibleProfiles.find(entry => entry.profile.id === profileId) || eligibleProfiles[0]
    readonly property var loadProfile: choice ? choice.profile : profile
    readonly property var measure: recipe.measurement || {}
    readonly property var adapters: vault.options.adapters || []
    readonly property var attached: adapters.find(a => a.selected)
    readonly property var supportedClients: (vault.options.clients || []).filter(c => c.available && (c.engine_ids || []).includes(vault.engineId))
    readonly property var trials: (vault.lastOptimization || {}).model === vault.selectedId
                                  ? (vault.lastOptimization.trials || []).filter(row => row.engine === vault.engineId) : []
    readonly property bool split: width >= 740
    readonly property bool showRates: trials.some(row => typeof (row.measurement || {}).tokens_per_second === "number")
    readonly property real maximumTrialValue: trials.reduce((high, row) => Math.max(high, trialValue(row)), 0)
    function trialValue(row) {
        const measurement = row.measurement || {}
        return (showRates ? measurement.tokens_per_second : measurement.elapsed_seconds) || 0
    }
    property string view: "Configuration"
    property bool showUnavailable: false
    property string contextInput: ""
    readonly property bool validContext: !contextInput || (/^\d+$/.test(contextInput) && +contextInput >= 32 && +contextInput <= 262144)
    readonly property bool contextApplies: ["llama","ollama","northcua","strata"].indexOf(vault.engineId) >= 0
    property string currentSelection: vault.selectedId
    onCurrentSelectionChanged: { view = "Configuration"; contextInput = ""; showUnavailable = false; profileId = ""; pickingProfile = false }
    onVisibleChanged: if (visible) view = "Configuration"
    spacing: Theme.compact ? 6 : 10

    function optimize() {
        const args = ["optimize", vault.selectedId, "--engine", vault.engineId]
        if (contextApplies && contextInput) args.push("--context", contextInput)
        vault.act(args, vault.t("optimizing"))
    }

    RowLayout {
        Layout.fillWidth: true
        VaultUi.Action { text: vault.t("back"); quiet: true; onClicked: vault.modelDetail = false }
        VaultUi.Hint { text: "My models"; Layout.fillWidth: true }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 10
        ModelUi.Badge { label: Format.badge(detailPage.model.name, detailPage.model.kind); tint: vault.modelColor(vault.selectedId); diameter: 45 }
        ModelUi.Title {
            title: detailPage.model.name || ""
            subtitle: [vault.kind(detailPage.model.kind), detailPage.model.quant, detailPage.model.format].filter(Boolean).join("  ·  ")
        }
        ModelUi.Chip { visible: detailPage.width >= 510; label: "Downloaded"; tint: Theme.cyan }
    }
    Flow {
        Layout.fillWidth: true; spacing: 6
        Repeater {
            model: ["Configuration", "Performance", "Files"]
            VaultUi.Action { required property string modelData; text: modelData; selected: detailPage.view === modelData; onClicked: detailPage.view = modelData }
        }
    }
    VaultUi.Scroller {
        id: scroll
        ColumnLayout {
            width: scroll.availableWidth; spacing: 9
            VaultUi.Hint { visible: vault.loadingOptions || !!vault.optionsError; text: vault.optionsError || vault.t("readingOptions"); Layout.fillWidth: true }
            VaultUi.Action { visible: !!vault.optionsError; text: vault.t("retry"); onClicked: vault.loadOptions() }

            GridLayout {
                visible: detailPage.view === "Configuration"
                Layout.fillWidth: true; columns: detailPage.split ? 2 : 1; columnSpacing: 12; rowSpacing: 10
                ModelUi.Panel {
                    Layout.alignment: Qt.AlignTop
                    Layout.preferredWidth: detailPage.split ? 54 : -1
                    ColumnLayout {
                        anchors.fill: parent; spacing: 8
                        VaultUi.Section { text: vault.t("engine") }
                        Flow {
                            Layout.fillWidth: true; spacing: 5
                            Repeater {
                                model: vault.availableEngines
                                VaultUi.Action {
                                    required property var modelData
                                    text: modelData.name; selected: vault.engineId === modelData.id
                                    onClicked: { vault.engineId = modelData.id; detailPage.profileId = ""; detailPage.pickingProfile = false }
                                }
                            }
                        }
                        VaultUi.Hint {
                            Layout.fillWidth: true
                            text: !vault.availableEngines.length ? vault.t("noEngine") : detailPage.engine.optimized ? vault.t("optimized")
                                  : detailPage.engine.can_optimize ? vault.t("optimizeHint") : detailPage.engine.optimize_reason || detailPage.engine.reason || vault.t("noOptimize")
                        }
                        RowLayout {
                            visible: detailPage.contextApplies && !!detailPage.engine.can_optimize
                            Layout.fillWidth: true
                            VaultUi.Hint { text: "Trial context"; Layout.fillWidth: true }
                            VaultUi.Search {
                                Layout.preferredWidth: 108; Layout.fillHeight: false
                                placeholderText: "2048 tokens"; Accessible.name: "Trial context in tokens"
                                text: detailPage.contextInput; maximumLength: 6
                                validator: IntValidator { bottom: 32; top: 262144 }
                                onTextEdited: detailPage.contextInput = text
                            }
                        }
                        VaultUi.Hint { visible: detailPage.contextApplies && !detailPage.validContext; text: "Choose 32 to 262144 tokens."; color: Theme.amber; Layout.fillWidth: true }
                        Flow {
                            Layout.fillWidth: true; spacing: 6
                            VaultUi.Action {
                                visible: !!detailPage.engine.can_optimize; primary: !detailPage.engine.optimized; text: vault.t("optimize")
                                enabled: !vault.working && !vault.loadingOptions && (!detailPage.contextApplies || detailPage.validContext)
                                onClicked: detailPage.optimize()
                            }
                            VaultUi.Action {
                                visible: (vault.options.engines || []).some(e => !e.available)
                                quiet: true; text: vault.t(detailPage.showUnavailable ? "hideEngines" : "otherEngines")
                                onClicked: detailPage.showUnavailable = !detailPage.showUnavailable
                            }
                            VaultUi.Action {
                                visible: !vault.availableEngines.length && !vault.loadingOptions
                                text: vault.t("engineHelp"); enabled: !vault.working
                                onClicked: vault.act(["docs"], vault.t("opening"))
                            }
                        }
                        VaultUi.Action {
                            visible: detailPage.trials.length > 0; text: "Compare " + detailPage.trials.length + " trials"; quiet: true
                            onClicked: detailPage.view = "Performance"
                        }
                        Repeater {
                            model: detailPage.showUnavailable ? (vault.options.engines || []).filter(e => !e.available) : []
                            VaultUi.Hint { required property var modelData; Layout.fillWidth: true; text: [modelData.name, modelData.reason].filter(Boolean).join("  ·  ") }
                        }
                        VaultUi.Rule {}
                        VaultUi.Section { visible: !!detailPage.loadProfile.id; text: "Load settings" }
                        VaultUi.Hint {
                            visible: !!detailPage.loadProfile.id; Layout.fillWidth: true
                            text: Format.profileTitle(detailPage.loadProfile)
                        }
                        VaultUi.Action {
                            visible: detailPage.eligibleProfiles.length > 1
                            text: detailPage.pickingProfile ? "Close profiles" : "Choose measured profile"
                            onClicked: detailPage.pickingProfile = !detailPage.pickingProfile
                        }
                        Repeater {
                            model: detailPage.pickingProfile ? detailPage.eligibleProfiles : []
                            RowLayout {
                                id: variant
                                required property var modelData
                                Layout.fillWidth: true
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    VaultUi.Label { Layout.fillWidth: true; text: Format.profileTitle(variant.modelData.profile); font.pixelSize: 13 }
                                    VaultUi.Hint { text: variant.modelData.profile.id; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere }
                                }
                                VaultUi.Action {
                                    text: detailPage.loadProfile.id === variant.modelData.profile.id ? "Selected" : "Select"
                                    selected: detailPage.loadProfile.id === variant.modelData.profile.id
                                    onClicked: { detailPage.profileId = variant.modelData.profile.id; detailPage.pickingProfile = false }
                                }
                            }
                        }
                        ModelUi.Fact { label: "Active adapter"; value: detailPage.attached ? detailPage.attached.name || detailPage.attached.id : "Base model only" }
                        VaultUi.Action { visible: !!vault.options.adapters_supported; text: vault.t("modelAddons"); onClicked: vault.go("addons") }
                    }
                }
                ModelUi.Panel {
                    Layout.alignment: Qt.AlignTop; Layout.preferredWidth: detailPage.split ? 46 : -1
                    tint: vault.modelColor(vault.selectedId); highlighted: true
                    ColumnLayout {
                        anchors.fill: parent; spacing: 8
                        VaultUi.Section { text: "Before loading" }
                        ModelUi.Fact { label: "Download size"; value: vault.size(detailPage.model.total_bytes || detailPage.model.bytes) || "Unknown" }
                        ModelUi.Fact { label: "Profile GPU budget"; value: typeof detailPage.loadProfile.gpu_required_mib === "number" ? vault.gib(detailPage.loadProfile.gpu_required_mib) : "Needs fit check" }
                        ModelUi.Fact { label: "Profile RAM budget"; value: typeof detailPage.loadProfile.host_required_bytes === "number" ? vault.gib(detailPage.loadProfile.host_required_bytes / 1048576) : "Unmeasured" }
                        CapacityGauge { vault: detailPage.vault; compact: true; Layout.fillWidth: true }
                        VaultUi.Hint { text: "Preview the next instance against current capacity."; Layout.fillWidth: true }
                        VaultUi.Action {
                            text: vault.t("start"); primary: true
                            enabled: !vault.working && !vault.loadingOptions && !!vault.engineId
                            onClicked: vault.previewModel(vault.selectedId, vault.engineId, detailPage.loadProfile.id || "")
                        }
                    }
                }
                ModelUi.Panel {
                    visible: detailPage.supportedClients.length > 0
                    Layout.columnSpan: detailPage.split ? 2 : 1
                    ColumnLayout {
                        anchors.fill: parent; spacing: 6
                        VaultUi.Section { text: vault.t("clients") }
                        Repeater {
                            model: detailPage.supportedClients
                            VaultUi.ListRow {
                                required property var modelData
                                readonly property bool configured: (modelData.configured_engines || []).includes(vault.engineId)
                                title: modelData.name
                                detail: configured ? vault.t("configured") : !detailPage.engine.optimized ? vault.t("setupHint") : "Ready to configure"
                                VaultUi.Action {
                                    text: vault.t(configured ? "open" : "setup")
                                    enabled: !!detailPage.engine.optimized && !vault.working && !vault.loadingOptions
                                    onClicked: vault.act([configured ? "open-client" : "configure", vault.selectedId, "--engine", vault.engineId, "--client", modelData.id], vault.t(configured ? "opening" : "configuring"))
                                }
                            }
                        }
                    }
                }
            }

            ModelUi.Panel {
                visible: detailPage.view === "Performance"
                ColumnLayout {
                    anchors.fill: parent; spacing: 9
                    VaultUi.Section { text: "Saved recipe" }
                    VaultUi.Hint { visible: !detailPage.recipe.profile; text: "Measure a trial on this hardware to record a recipe."; Layout.fillWidth: true }
                    ModelUi.Fact { label: "Engine"; value: detailPage.engine.name || "Unavailable" }
                    ModelUi.Fact { label: "Generation rate"; value: Format.number(detailPage.measure.tokens_per_second, "tok/s", 1) }
                    ModelUi.Fact { label: "Trial duration"; value: Format.number(detailPage.measure.elapsed_seconds, "s", 2) }
                    ModelUi.Fact { label: "Context"; value: detailPage.profile.context > 0 ? detailPage.profile.context + " tokens" : "Unavailable" }
                    ModelUi.Fact { label: "Settings"; value: detailPage.recipe.profile ? Format.trialTitle(detailPage.profile) : "Unmeasured" }
                    VaultUi.Rule {}
                    VaultUi.Section { text: "Latest optimization trials" }
                    VaultUi.Hint { visible: !detailPage.trials.length; text: "Run Auto optimize to compare trials here."; Layout.fillWidth: true }
                    Repeater {
                        model: detailPage.trials
                        ColumnLayout {
                            id: comparison
                            required property var modelData
                            Layout.fillWidth: true; spacing: 5
                            readonly property real score: detailPage.trialValue(modelData)
                            readonly property bool winner: !!modelData.profile && modelData.profile.id === detailPage.profile.id
                            RowLayout {
                                Layout.fillWidth: true
                                VaultUi.Label { Layout.fillWidth: true; text: Format.trialTitle(comparison.modelData.profile); font.pixelSize: 13 }
                                VaultUi.Label {
                                    visible: comparison.score > 0
                                    text: Format.number(comparison.score, detailPage.showRates ? "tok/s" : "s", 1)
                                    color: comparison.winner ? Theme.cyan : Theme.text
                                }
                                ModelUi.Chip {
                                    label: comparison.modelData.status === "failed" ? "Failed" : comparison.winner ? "Saved recipe" : "Passed"
                                    tint: comparison.modelData.status === "failed" ? Theme.red : comparison.winner ? Theme.cyan : Theme.muted
                                }
                            }
                            Rectangle {
                                id: track
                                visible: comparison.score > 0; Layout.fillWidth: true; implicitHeight: 5; radius: 2
                                color: Theme.raised
                                Rectangle {
                                    height: parent.height; radius: 2; color: comparison.winner ? Theme.cyan : Theme.violet
                                    width: track.width * comparison.score / Math.max(0.001, detailPage.maximumTrialValue)
                                }
                            }
                            VaultUi.Hint {
                                visible: comparison.modelData.status === "failed"
                                text: comparison.modelData.reason || "Trial failed"; Layout.fillWidth: true
                            }
                        }
                    }
                }
            }
            ModelUi.Panel {
                visible: detailPage.view === "Files"
                ColumnLayout {
                    anchors.fill: parent; spacing: 7
                    VaultUi.Section { text: "Downloaded files" }
                    ModelUi.Fact { label: "Total file size"; value: vault.size(detailPage.model.total_bytes || detailPage.model.bytes) || "Unknown" }
                    ModelUi.Fact { visible: !!detailPage.model.source_repo; label: "Repository"; value: detailPage.model.source_repo || "" }
                    VaultUi.Hint { visible: !(detailPage.model.required || []).length; text: "The controller did not report individual files." }
                    Repeater {
                        model: detailPage.model.required || []
                        VaultUi.Label { required property string modelData; Layout.fillWidth: true; text: modelData; wrapMode: Text.WrapAnywhere; font.pixelSize: 12 }
                    }
                    Flow {
                        Layout.fillWidth: true; spacing: 6
                        VaultUi.Action { text: "Open vault folder"; onClicked: vault.act(["folder"], vault.t("opening")) }
                        VaultUi.Action {
                            visible: /^[a-zA-Z0-9_.-]+\/[a-zA-Z0-9_.-]+$/.test(detailPage.model.source_repo || "")
                            text: "Model source"
                            onClicked: Qt.openUrlExternally("https://huggingface.co/" + detailPage.model.source_repo)
                        }
                    }
                }
            }
        }
    }
}
