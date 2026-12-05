import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: detailPage
    required property var vault
    readonly property var model: vault.selected || {}
    readonly property bool filesOnly: model.kind === "local" || (!!model.installed && model.ready === false)
    readonly property var engine: vault.engine || {}
    readonly property var recipe: engine.recipe || {}
    readonly property var profile: recipe.profile || {}
    property string profileId: ""
    property bool pickingProfile: false
    readonly property var eligibleProfiles: Format.uniqueRecipes((model.load_profiles || []).filter(entry => entry.engine === vault.engineId), profileId)
    readonly property var choice: eligibleProfiles.find(entry => entry.profile.id === profileId) || eligibleProfiles[0]
    readonly property var loadProfile: choice ? choice.profile : profile
    readonly property var measure: recipe.measurement || {}
    readonly property var currentFit: choice ? Object.assign({
        model: vault.selectedId
    }, choice.preview || {}) : {}
    readonly property var cap: vault.inventory.capacity || {}
    readonly property bool sidebar: width >= 1120
    readonly property var adapters: vault.options.adapters || []
    readonly property var attached: adapters.find(a => a.selected)
    readonly property var supportedClients: (vault.options.clients || []).filter(c => c.available && (c.engine_ids || []).includes(vault.engineId))
    readonly property var trials: (vault.lastOptimization || {}).model === vault.selectedId ? (vault.lastOptimization.trials || []).filter(row => row.engine === vault.engineId) : []
    readonly property bool split: width >= 740
    readonly property bool showRates: trials.some(row => typeof (row.measurement || {}).tokens_per_second === "number")
    readonly property real maximumTrialValue: trials.reduce((high, row) => Math.max(high, trialValue(row)), 0)
    function trialValue(row) {
        const measurement = row.measurement || {};
        return (showRates ? measurement.tokens_per_second : measurement.elapsed_seconds) || 0;
    }
    property string view: "Configuration"
    property bool showUnavailable: false
    property string contextInput: ""
    readonly property bool validContext: !contextInput || (/^\d+$/.test(contextInput) && +contextInput >= 32 && +contextInput <= 262144)
    readonly property bool contextApplies: ["llama", "ollama", "northcua", "strata"].indexOf(vault.engineId) >= 0
    property string currentSelection: vault.selectedId
    onCurrentSelectionChanged: {
        view = filesOnly ? "Files" : "Configuration";
        contextInput = "";
        showUnavailable = false;
        profileId = "";
        pickingProfile = false;
    }
    onVisibleChanged: if (visible)
        view = filesOnly ? "Files" : "Configuration"
    onFilesOnlyChanged: if (visible) view = filesOnly ? "Files" : "Configuration"
    spacing: Theme.compact ? 6 : 10

    function optimize() {
        const args = ["optimize", vault.selectedId, "--engine", vault.engineId];
        if (contextApplies && contextInput)
            args.push("--context", contextInput);
        vault.act(args, vault.t("optimizing"));
    }

    VaultUi.Scroller {
        id: scroll
        RowLayout {
            width: scroll.availableWidth
            spacing: 12
            PaneOrder {scope:"detail.columns"; panes:[detailSidebar,detailBody]; titles:["Capacity","Model details"]}
            ColumnLayout {
                id: detailSidebar
                visible: detailPage.sidebar
                Layout.fillWidth: true
                Layout.preferredWidth: 25
                Layout.alignment: Qt.AlignTop
                spacing: 12
                ModelUi.Title {
                    title: "My models"
                    subtitle: "Manage, configure, and load local AI models."
                }
                ModelUi.Panel {
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8
                        VaultUi.Section {
                            text: vault.poolTitle() + " capacity"
                            font.pixelSize: 16
                        }
                        LibraryMemory {
                            vault: detailPage.vault
                            stacked: true
                        }
                    }
                }
            }
            ColumnLayout {
                id: detailBody
                Layout.fillWidth: true
                Layout.preferredWidth: 75
                Layout.alignment: Qt.AlignTop
                spacing: 9
                RowLayout {
                    Layout.fillWidth: true
                    VaultUi.Action {
                        text: "←  Back to " + (({"capacity":"Live & capacity", "live":"Live & capacity", "find":"Find"})[vault.detailOrigin] || "My models")
                        selected: true
                        implicitHeight: 32
                        onClicked: vault.backFromDetail()
                    }
                    VaultUi.Hint {
                        text: "My models   /   " + (detailPage.model.name || "")
                        Layout.fillWidth: true
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ModelUi.Badge {
                        label: Format.badge(detailPage.model.name, detailPage.model.kind)
                        tint: vault.modelColor(vault.selectedId)
                        diameter: detailPage.width >= 720 ? 66 : 42
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        VaultUi.Heading {
                            text: detailPage.model.name || ""
                            Layout.fillWidth: true
                            font.pixelSize: detailPage.width >= 720 ? 28 : 21
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 5
                            ModelUi.Chip {
                                label: vault.kind(detailPage.model.kind) || "Model"
                                tint: vault.modelColor(vault.selectedId)
                            }
                            ModelUi.Chip {
                                visible: !!(detailPage.model.quant || detailPage.model.format)
                                label: detailPage.model.quant || String(detailPage.model.format || "").toUpperCase()
                                tint: Theme.muted
                            }
                            ModelUi.Chip {
                                label: detailPage.model.ready ? "Downloaded" : detailPage.model.library_state || "Unavailable"
                                tint: Theme.cyan
                            }
                        }
                    }
                    ColumnLayout {
                        visible: detailPage.width >= 820
                        spacing: 4
                        VaultUi.Hint {
                            text: "Download size"
                        }
                        VaultUi.Section {
                            text: vault.size(detailPage.model.total_bytes || detailPage.model.bytes) || "Unknown"
                            font.pixelSize: 21
                        }
                    }
                    Rectangle {
                        visible: detailPage.width >= 820
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 36
                        color: Theme.line
                    }
                    ColumnLayout {
                        visible: detailPage.width >= 820
                        spacing: 4
                        VaultUi.Hint {
                            text: "Runtime budget"
                        }
                        VaultUi.Section {
                            text: vault.formatMemory(detailPage.currentFit.required_mib ?? detailPage.model.budget_mib)
                            font.pixelSize: 21
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 5
                    Repeater {
                        model: detailPage.filesOnly ? ["Files"] : ["Configuration", "Performance", "Files"]
                        VaultUi.Action {
                            required property string modelData
                            text: modelData
                            selected: detailPage.view === modelData
                            tint: vault.modelColor(vault.selectedId)
                            onClicked: detailPage.view = modelData
                        }
                    }
                }
                VaultUi.Hint {
                    visible: !detailPage.filesOnly && (vault.loadingOptions || !!vault.optionsError)
                    text: vault.optionsError || vault.t("readingOptions")
                    Layout.fillWidth: true
                }
                VaultUi.Action {
                    visible: !detailPage.filesOnly && !!vault.optionsError
                    text: vault.t("retry")
                    onClicked: vault.loadOptions()
                }

                GridLayout {
                    visible: detailPage.view === "Configuration"
                    Layout.fillWidth: true
                    columns: detailPage.split ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 10
                    PaneOrder {scope:"detail.configuration"; panes:[configColumn,loadCard]; titles:["Settings","Launch preview"]}
                    ColumnLayout {
                        id: configColumn
                        PaneOrder {scope:"detail.tools"; panes:[configCard,clientsCard]; titles:["Configuration","Chat tools"]}
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: detailPage.split ? 52 : 1
                        spacing: 8
                        ModelUi.Panel {
                            id: configCard
                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 8
                                VaultUi.Section {
                                    text: "Configuration"
                                    font.pixelSize: 18
                                }
                                VaultUi.Rule {}
                                VaultUi.Hint {
                                    text: vault.t("engine")
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 5
                                    Repeater {
                                        model: vault.availableEngines
                                        VaultUi.Action {
                                            required property var modelData
                                            text: modelData.name
                                            selected: vault.engineId === modelData.id
                                            tint: vault.modelColor(vault.selectedId)
                                            onClicked: {
                                                vault.engineId = modelData.id;
                                                detailPage.profileId = "";
                                                detailPage.pickingProfile = false;
                                            }
                                        }
                                    }
                                }
                                VaultUi.Hint {
                                    Layout.fillWidth: true
                                    text: !vault.availableEngines.length ? vault.t("noEngine") : detailPage.engine.optimized ? vault.t("optimized") : detailPage.engine.can_optimize ? vault.t("optimizeHint") : detailPage.engine.optimize_reason || detailPage.engine.reason || vault.t("noOptimize")
                                }
                                RowLayout {
                                    visible: detailPage.contextApplies && !!detailPage.engine.can_optimize
                                    Layout.fillWidth: true
                                    VaultUi.Hint {
                                        text: "Trial context"
                                        Layout.fillWidth: true
                                    }
                                    VaultUi.Search {
                                        Layout.preferredWidth: 108
                                        Layout.fillHeight: false
                                        placeholderText: "2048 tokens"
                                        Accessible.name: "Trial context in tokens"
                                        text: detailPage.contextInput
                                        maximumLength: 6
                                        validator: IntValidator {
                                            bottom: 32
                                            top: 262144
                                        }
                                        onTextEdited: detailPage.contextInput = text
                                    }
                                }
                                VaultUi.Hint {
                                    visible: detailPage.contextApplies && !detailPage.validContext
                                    text: "Choose 32 to 262144 tokens."
                                    color: Theme.amber
                                    Layout.fillWidth: true
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    VaultUi.Action {
                                        visible: !!detailPage.engine.can_optimize
                                        primary: true
                                        tint: vault.modelColor(vault.selectedId)
                                        text: vault.t("optimize")
                                        enabled: !!detailPage.model.ready && !vault.working && !vault.loadingOptions && (!detailPage.contextApplies || detailPage.validContext)
                                        onClicked: detailPage.optimize()
                                    }
                                    VaultUi.Action {
                                        visible: (vault.options.engines || []).some(e => !e.available)
                                        quiet: true
                                        text: vault.t(detailPage.showUnavailable ? "hideEngines" : "otherEngines")
                                        onClicked: detailPage.showUnavailable = !detailPage.showUnavailable
                                    }
                                    VaultUi.Action {
                                        visible: !vault.availableEngines.length && !vault.loadingOptions
                                        text: vault.t("engineHelp")
                                        enabled: !vault.working
                                        onClicked: vault.act(["docs"], vault.t("opening"))
                                    }
                                }
                                VaultUi.Action {
                                    visible: detailPage.trials.length > 0
                                    text: "Compare " + detailPage.trials.length + " trials"
                                    quiet: true
                                    onClicked: detailPage.view = "Performance"
                                }
                                Repeater {
                                    model: detailPage.showUnavailable ? (vault.options.engines || []).filter(e => !e.available) : []
                                    VaultUi.Hint {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        text: [modelData.name, modelData.reason].filter(Boolean).join("  ·  ")
                                    }
                                }
                                VaultUi.Rule {}
                                VaultUi.Section {
                                    visible: !!detailPage.loadProfile.id
                                    text: "Measured configuration"
                                }
                                GridLayout {
                                    visible: !!detailPage.loadProfile.id
                                    Layout.fillWidth: true
                                    columns: 2
                                    columnSpacing: 5
                                    rowSpacing: 5
                                    LibraryReadout {
                                        label: "Context"
                                        value: detailPage.loadProfile.context ? detailPage.loadProfile.context + " tokens" : "Unmeasured"
                                    }
                                    LibraryReadout {
                                        label: "KV cache"
                                        value: String(detailPage.loadProfile.cache || "Unspecified").toUpperCase()
                                    }
                                    LibraryReadout {
                                        label: "Sessions"
                                        value: detailPage.loadProfile.sessions ? String(detailPage.loadProfile.sessions) : "Unspecified"
                                    }
                                    LibraryReadout {
                                        label: "GPU layers"
                                        value: typeof detailPage.loadProfile.gpu_layers === "number" ? String(detailPage.loadProfile.gpu_layers) : "Engine default"
                                    }
                                }
                                VaultUi.Hint {
                                    visible: !!detailPage.loadProfile.id
                                    text: detailPage.contextApplies ? Format.measuredSpeed(detailPage.loadProfile, detailPage.recipe.profile?.id === detailPage.loadProfile.id ? detailPage.measure : null) : Format.testedDuration(detailPage.loadProfile, detailPage.recipe.profile?.id === detailPage.loadProfile.id ? detailPage.measure : null)
                                    Layout.fillWidth: true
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
                                            Layout.fillWidth: true
                                            spacing: 2
                                            VaultUi.Label {
                                                Layout.fillWidth: true
                                                text: Format.profileTitle(variant.modelData.profile)
                                                font.pixelSize: 13
                                            }
                                            VaultUi.Hint {
                                                text: variant.modelData.profile.id
                                                Layout.fillWidth: true
                                                wrapMode: Text.WrapAnywhere
                                            }
                                        }
                                        VaultUi.Action {
                                            text: detailPage.loadProfile.id === variant.modelData.profile.id ? "Selected" : "Select"
                                            selected: detailPage.loadProfile.id === variant.modelData.profile.id
                                            onClicked: {
                                                detailPage.profileId = variant.modelData.profile.id;
                                                detailPage.pickingProfile = false;
                                            }
                                        }
                                    }
                                }
                                ModelUi.Fact {
                                    label: "Active adapter"
                                    value: detailPage.attached ? detailPage.attached.name || detailPage.attached.id : "Base model only"
                                }
                                VaultUi.Action {
                                    visible: !!vault.options.adapters_supported
                                    text: vault.t("modelAddons")
                                    onClicked: vault.openAdapters(detailPage.model, "library")
                                }
                            }
                        }
                        ModelUi.Panel {
                            id: clientsCard
                            visible: detailPage.supportedClients.length > 0
                            padding: 9
                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 6
                                VaultUi.Section {
                                    text: vault.t("clients")
                                }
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
                        id: loadCard
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: detailPage.split ? 46 : -1
                        tint: vault.modelColor(vault.selectedId)
                        highlighted: true
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 8
                            VaultUi.Section {
                                text: "Preview before loading"
                                font.pixelSize: 18
                            }
                            VaultUi.Hint {
                                Layout.fillWidth: true
                                text: detailPage.currentFit.state === "fits" ? "Fits with your current models" : detailPage.currentFit.state === "conflict" ? detailPage.currentFit.reason || "More memory needed" : "Review a fresh capacity check before starting the model."
                                color: detailPage.currentFit.state === "fits" ? Theme.cyan : detailPage.currentFit.state === "conflict" ? Theme.red : Theme.muted
                                font.weight: Font.DemiBold
                                font.pixelSize: 14
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                LibraryReadout {
                                    label: "GPU budget"
                                    value: vault.formatMemory(detailPage.loadProfile.gpu_required_mib)
                                }
                                LibraryReadout {
                                    label: "RAM budget"
                                    value: typeof detailPage.loadProfile.host_required_bytes === "number" ? vault.formatMemory(detailPage.loadProfile.host_required_bytes / 1048576) : "Unmeasured"
                                }
                            }
                            VaultUi.Rule {}
                            LibraryMemory {
                                vault: detailPage.vault
                                preview: detailPage.currentFit.state ? detailPage.currentFit : null
                            }
                            VaultUi.Action {
                                text: vault.t("start")
                                primary: true
                                enabled: !!detailPage.model.ready && !vault.working && !vault.loadingOptions && !!vault.engineId
                                onClicked: vault.previewModel(vault.selectedId, vault.engineId, detailPage.loadProfile.id || "")
                            }
                        }
                    }
                }

                ModelUi.Panel {
                    visible: detailPage.view === "Performance"
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 9
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            NavGlyph {
                                symbol: "live"
                                ink: Theme.violet
                                implicitWidth: 28
                                implicitHeight: 28
                            }
                            VaultUi.Section {
                                text: "Optimization results"
                                font.pixelSize: 20
                                Layout.fillWidth: true
                            }
                            ModelUi.Chip {
                                visible: !!detailPage.recipe.profile
                                label: "Saved recipe"
                                tint: Theme.cyan
                            }
                        }
                        VaultUi.Rule {}
                        VaultUi.Hint {
                            visible: !detailPage.recipe.profile
                            text: "Measure a trial on this hardware to record a recipe."
                            Layout.fillWidth: true
                        }
                        ModelUi.Fact {
                            label: "Engine"
                            value: detailPage.engine.name || "Unavailable"
                        }
                        ModelUi.Fact {
                            label: "Generation rate"
                            value: Format.number(detailPage.measure.tokens_per_second, "tok/s", 1)
                        }
                        ModelUi.Fact {
                            label: "Trial duration"
                            value: Format.number(detailPage.measure.elapsed_seconds, "s", 2)
                        }
                        ModelUi.Fact {
                            label: "Context"
                            value: detailPage.profile.context > 0 ? detailPage.profile.context + " tokens" : "Unavailable"
                        }
                        ModelUi.Fact {
                            label: "Settings"
                            value: detailPage.recipe.profile ? Format.trialTitle(detailPage.profile) : "Unmeasured"
                        }
                        VaultUi.Rule {}
                        VaultUi.Section {
                            text: "Latest optimization trials"
                        }
                        VaultUi.Hint {
                            visible: !detailPage.trials.length
                            text: "Run Auto optimize to compare trials here."
                            Layout.fillWidth: true
                        }
                        Repeater {
                            model: detailPage.trials
                            ColumnLayout {
                                id: comparison
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 5
                                readonly property real score: detailPage.trialValue(modelData)
                                readonly property bool winner: !!modelData.profile && modelData.profile.id === detailPage.profile.id
                                RowLayout {
                                    Layout.fillWidth: true
                                    VaultUi.Label {
                                        Layout.fillWidth: true
                                        text: Format.trialTitle(comparison.modelData.profile)
                                        font.pixelSize: 13
                                    }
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
                                    visible: comparison.score > 0
                                    Layout.fillWidth: true
                                    implicitHeight: 10
                                    radius: 3
                                    color: Theme.raised
                                    Rectangle {
                                        height: parent.height
                                        radius: 2
                                        color: comparison.winner ? Theme.cyan : Theme.violet
                                        width: track.width * comparison.score / Math.max(0.001, detailPage.maximumTrialValue)
                                    }
                                }
                                VaultUi.Hint {
                                    visible: comparison.modelData.status === "failed"
                                    text: comparison.modelData.reason || "Trial failed"
                                    Layout.fillWidth: true
                                }
                            }
                        }
                    }
                }
                ModelUi.Panel {
                    visible: detailPage.view === "Files"
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 7
                        VaultUi.Section {
                            text: "Downloaded files"
                        }
                        VaultUi.Hint {
                            visible: !!(detailPage.model.enable_reason || detailPage.model.library_reason)
                            Layout.fillWidth: true
                            text: detailPage.model.enable_reason || detailPage.model.library_reason || ""
                        }
                        VaultUi.Action {
                            visible: detailPage.model.can_enable === true
                            text: "Enable in Vault"
                            primary: true
                            enabled: !vault.working
                            onClicked: vault.enableLocal(detailPage.model.id)
                        }
                        VaultUi.Label {
                            visible: !!detailPage.model.source_library
                            Layout.fillWidth: true
                            wrapMode: Text.WrapAnywhere
                            text: detailPage.model.source_library ? "Library folder    " + detailPage.model.source_library : ""
                        }
                        ModelUi.Fact {
                            label: "Total file size"
                            value: vault.size(detailPage.model.total_bytes || detailPage.model.bytes) || "Unknown"
                        }
                        ModelUi.Fact {
                            visible: !!detailPage.model.source_repo
                            label: "Repository"
                            value: detailPage.model.source_repo || ""
                        }
                        VaultUi.Hint {
                            visible: !(detailPage.model.required || []).length
                            text: "The controller did not report individual files."
                        }
                        Repeater {
                            model: detailPage.model.required || []
                            VaultUi.Label {
                                required property string modelData
                                Layout.fillWidth: true
                                text: modelData
                                wrapMode: Text.WrapAnywhere
                                font.pixelSize: 12
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            VaultUi.Action {
                                text: detailPage.model.source_library ? "Open library folder" : "Open vault folder"
                                enabled: detailPage.model.library_state !== "offline"
                                onClicked: {
                                    const path = detailPage.model.source_library || ""
                                    if (path.startsWith("/"))
                                        Qt.openUrlExternally("file://" + path.split("/").map(encodeURIComponent).join("/"))
                                    else vault.act(["folder"], vault.t("opening"))
                                }
                            }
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
}
