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
    onCurrentBaseChanged: {
        selectedKey = "";
        picking = false;
    }
    spacing: Theme.compact ? 6 : 11

    function key(row) {
        return row.repo && row.file ? row.repo + "/" + row.file + "@" + (row.revision || "") : row.id || row.filename;
    }
    function selectAdapter(row) {
        selectedKey = key(row);
    }
    function download(row) {
        vault.act(["add-adapter", vault.selectedId].concat(vault.assetArgs(row)), vault.t("downloading").arg(row.name || row.repo));
    }

    readonly property var cap: vault.inventory.capacity || {}
    readonly property var hw: vault.inventory.hardware || {}
    readonly property bool desktop: width >= 1050
    function toggleAdapter(row) {
        selectAdapter(row);
        vault.act(["use-adapter", vault.selectedId, row.selected ? "--none" : row.id], vault.t("updating"));
    }
    function optimizeSelection() {
        if (!candidate || !isLocal || !canTune)
            return;
        if (candidate.selected)
            vault.act(["optimize", vault.selectedId, "--engine", "llama"], vault.t("optimizing"));
        else
            vault.attachAndOptimize(vault.selectedId, candidate.id);
    }
    component AdapterItem: Item {
        id: adapter
        required property var row
        required property bool local
        readonly property bool selected: !!page.candidate && page.key(page.candidate) === page.key(row)
        Layout.fillWidth: true
        implicitHeight: Theme.compact ? 72 : 84
        Surface {
            anchors.fill: parent
            tint: Theme.violet
            neutral: !adapter.selected
            emphasis: adapter.selected ? 0.85 : 0.3
            radius: 7
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 7
            spacing: 3
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                NavGlyph {
                    symbol: "file"
                    ink: Theme.violet
                    implicitWidth: 24
                    implicitHeight: 24
                }
                VaultUi.Section {
                    Layout.fillWidth: true
                    text: adapter.row.name || adapter.row.repo || adapter.row.id
                    maximumLineCount: 1
                    elide: Text.ElideMiddle
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 5
                VaultUi.Action {
                    text: "Inspect"
                    selected: adapter.selected
                    onClicked: page.selectAdapter(adapter.row)
                }
                VaultUi.Action {
                    text: adapter.local ? vault.t(adapter.row.selected ? "detach" : "attach") : vault.t("download")
                    enabled: !vault.working && (adapter.local ? adapter.row.selected || adapter.row.verified !== false : adapter.row.downloadable !== false)
                    onClicked: {
                        if (adapter.local)
                            page.toggleAdapter(adapter.row);
                        else {
                            page.selectAdapter(adapter.row);
                            page.download(adapter.row);
                        }
                    }
                }
            }
        }
    }
    VaultUi.Scroller {
        id: sc
        ColumnLayout {
            width: sc.availableWidth
            spacing: 9
            GridLayout {
                columns: page.desktop ? 5 : 2
                columnSpacing: 8
                rowSpacing: 6
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.columnSpan: page.desktop ? 1 : 2
                    Layout.preferredWidth: page.desktop ? 400 : 1
                    spacing: 2
                    VaultUi.Heading {
                        text: "Customize a model with an adapter."
                        Layout.fillWidth: true
                        font.pixelSize: 24
                    }
                    VaultUi.Hint {
                        text: "Choose a compatible LoRA, then optimize the combined profile."
                        Layout.fillWidth: true
                    }
                }
                LibraryMetric {
                    label: "GPU activity"
                    value: typeof page.hw.utilization === "number" ? page.hw.utilization + "%" : "Unavailable"
                    symbol: "live"
                    tint: Theme.amber
                }
                LibraryMetric {
                    label: "Measured in use"
                    value: vault.formatMemory(page.cap.used_mib)
                    symbol: "capacity"
                    tint: Theme.cyan
                }
                LibraryMetric {
                    label: "Model budgets"
                    value: vault.formatMemory(page.cap.budget_mib)
                    symbol: "capacity"
                    tint: Theme.violet
                }
                LibraryMetric {
                    label: "Available"
                    value: vault.formatMemory(page.cap.available_mib)
                    symbol: "memory"
                    tint: Theme.cyan
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: page.desktop ? 3 : page.wide ? 2 : 1
                columnSpacing: 9
                rowSpacing: 9
                ModelUi.Panel {
                    Layout.preferredWidth: page.desktop ? 26 : 1
                    Layout.alignment: Qt.AlignTop
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8
                        VaultUi.Section {
                            text: "Adapter browser"
                            font.pixelSize: 17
                        }
                        VaultUi.Hint {
                            text: "Base model"
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 7
                            ModelUi.Badge {
                                visible: !!page.base.id
                                label: Format.badge(page.base.name, page.base.kind)
                                tint: vault.modelColor(vault.selectedId)
                                diameter: 35
                            }
                            VaultUi.Section {
                                Layout.fillWidth: true
                                text: page.base.name || vault.t("noBase")
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                        VaultUi.Action {
                            visible: !!vault.library.length
                            text: vault.t(page.picking ? "cancel" : "changeModel")
                            onClicked: page.picking = !page.picking
                        }
                        VaultUi.Action {
                            visible: !vault.library.length
                            text: vault.t("findHeading")
                            onClicked: vault.go("find")
                        }
                        Repeater {
                            model: page.picking ? vault.library : []
                            VaultUi.Action {
                                required property var modelData
                                text: modelData.name
                                selected: vault.selectedId === modelData.id
                                onClicked: {
                                    vault.chooseModel(modelData.id);
                                    page.picking = false;
                                }
                            }
                        }
                        VaultUi.Rule {}
                        VaultUi.Hint {
                            text: "Hugging Face search"
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            VaultUi.Search {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 50
                                text: vault.addonText
                                placeholderText: vault.t("adapterQuery")
                                Accessible.name: placeholderText
                                onTextEdited: {
                                    vault.addonText = text;
                                    vault.browsed = false;
                                    vault.addonResults = [];
                                    vault.addonError = "";
                                }
                                onAccepted: if (vault.options.adapters_supported)
                                    vault.browseAddons()
                            }
                            VaultUi.Action {
                                text: vault.t("search")
                                enabled: !!vault.options.adapters_supported
                                onClicked: vault.browseAddons()
                            }
                        }
                        VaultUi.Hint {
                            visible: vault.loadingAddons || !!vault.addonError || (vault.browsed && !vault.addonResults.length) || vault.loadingOptions || !!vault.optionsError || !!vault.selected && !vault.options.adapters_supported
                            Layout.fillWidth: true
                            text: vault.loadingOptions ? vault.t("readingOptions") : vault.optionsError || (!vault.options.adapters_supported ? vault.options.adapters_reason || vault.t("unsupported") : vault.loadingAddons ? vault.t("searching") : vault.addonError || vault.t("noAddons"))
                        }
                        VaultUi.Action {
                            visible: !!vault.optionsError
                            text: vault.t("retry")
                            onClicked: vault.loadOptions()
                        }
                        Repeater {
                            model: vault.addonResults
                            AdapterItem {
                                required property var modelData
                                row: modelData
                                local: false
                            }
                        }
                        VaultUi.Section {
                            text: vault.t("savedAddons")
                        }
                        VaultUi.Hint {
                            visible: !page.saved.length
                            text: vault.t("noSaved")
                            Layout.fillWidth: true
                        }
                        Repeater {
                            model: page.saved
                            AdapterItem {
                                required property var modelData
                                row: modelData
                                local: true
                            }
                        }
                    }
                }
                ModelUi.Panel {
                    Layout.preferredWidth: page.desktop ? 43 : 1
                    Layout.alignment: Qt.AlignTop
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 13
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            LibraryPairCard {
                                tint: vault.modelColor(vault.selectedId)
                                highlighted: !!page.base.id
                                name: page.base.name || "Choose a base model"
                                kind: "Base model"
                                badge: Format.badge(page.base.name, page.base.kind)
                                leftValue: vault.formatMemory(page.base.budget_mib)
                                leftLabel: "budget"
                                rightValue: vault.size(page.base.bytes) || "Unknown"
                                rightLabel: "on disk"
                            }
                            NavGlyph {
                                symbol: "link"
                                ink: Theme.muted
                                implicitWidth: 22
                                implicitHeight: 22
                            }
                            LibraryPairCard {
                                tint: Theme.cyan
                                highlighted: !!page.candidate
                                name: page.candidate ? page.candidate.name || page.candidate.filename || page.candidate.file || page.candidate.id : "Select an adapter"
                                kind: "Adapter"
                                leftValue: String((page.candidate || {}).format || (page.candidate || {}).source_format || "Unknown").toUpperCase()
                                leftLabel: "format"
                                rightValue: "LoRA"
                                rightLabel: "type"
                            }
                        }
                        ModelUi.Panel {
                            padding: 9
                            tint: Theme.amber
                            highlighted: true
                            RowLayout {
                                anchors.fill: parent
                                NavGlyph {
                                    symbol: "live"
                                    ink: Theme.amber
                                }
                                VaultUi.Section {
                                    Layout.fillWidth: true
                                    text: "Measure the combined profile before loading."
                                    color: Theme.amber
                                }
                            }
                        }
                        VaultUi.Section {
                            text: "Profile comparison"
                            font.pixelSize: 16
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            ModelUi.Panel {
                                Layout.preferredWidth: 1
                                padding: 9
                                tint: vault.modelColor(vault.selectedId)
                                highlighted: true
                                ColumnLayout {
                                    anchors.fill: parent
                                    spacing: 6
                                    VaultUi.Section {
                                        text: "Base model"
                                    }
                                    VaultUi.Rule {}
                                    VaultUi.Hint {
                                        text: "Runtime budget"
                                    }
                                    VaultUi.Section {
                                        text: page.saved.some(a => a.selected) ? "Unmeasured" : vault.formatMemory(page.base.budget_mib)
                                        Layout.fillWidth: true
                                    }
                                    VaultUi.Hint {
                                        text: vault.kind(page.base.kind) || "No base selected"
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                            ModelUi.Panel {
                                Layout.preferredWidth: 1
                                padding: 9
                                tint: Theme.cyan
                                highlighted: true
                                ColumnLayout {
                                    anchors.fill: parent
                                    spacing: 6
                                    VaultUi.Section {
                                        text: "With adapter"
                                    }
                                    VaultUi.Rule {}
                                    VaultUi.Hint {
                                        text: "Measured GPU budget"
                                    }
                                    VaultUi.Section {
                                        text: page.candidate && page.candidate.selected && typeof page.activeProfile.gpu_required_mib === "number" ? vault.formatMemory(page.activeProfile.gpu_required_mib) : "Needs fit check"
                                        Layout.fillWidth: true
                                    }
                                    VaultUi.Hint {
                                        text: page.candidate ? page.candidate.name || page.candidate.id : "Select an adapter"
                                        maximumLineCount: 1
                                        elide: Text.ElideMiddle
                                        Layout.fillWidth: true
                                    }
                                }
                            }
                        }
                        VaultUi.Hint {
                            Layout.fillWidth: true
                            text: (page.candidate || {}).reason || (page.candidate ? (page.candidate.verified === false ? vault.t("verifyAgain") : page.isLocal ? vault.t(page.candidate.selected ? "attached" : "saved") : "Download the adapter to attach it to this model.") : "Select a Hugging Face result or a saved adapter.")
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 5
                            VaultUi.Action {
                                text: (page.candidate || {}).selected ? vault.t("optimize") : "Attach and optimize"
                                primary: true
                                enabled: page.isLocal && page.canTune && !vault.working && (page.canAttach || !!(page.candidate || {}).selected)
                                onClicked: page.optimizeSelection()
                            }
                            VaultUi.Action {
                                visible: page.saved.some(r => r.selected)
                                text: "Use base model only"
                                enabled: !vault.working
                                onClicked: vault.act(["use-adapter", vault.selectedId, "--none"], vault.t("updating"))
                            }
                        }
                    }
                }
                ColumnLayout {
                    Layout.columnSpan: page.wide && !page.desktop ? 2 : 1
                    Layout.preferredWidth: page.desktop ? 31 : 1
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 9
                    ModelUi.Panel {
                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 4
                            VaultUi.Section {
                                text: "Compatibility"
                                font.pixelSize: 17
                            }
                            RowLayout {
                                visible: !!page.candidate
                                Layout.fillWidth: true
                                VaultUi.Hint {
                                    text: "Base match"
                                    Layout.fillWidth: true
                                }
                                ModelUi.Chip {
                                    label: page.isLocal || (page.candidate || {}).compatible === true ? "Match" : (page.candidate || {}).compatible === false ? "Incompatible" : "Unknown"
                                    tint: page.isLocal || (page.candidate || {}).compatible === true ? Theme.cyan : Theme.amber
                                }
                            }
                            VaultUi.Rule {
                                visible: !!page.candidate
                            }
                            ModelUi.Fact {
                                label: "Declared base"
                                value: (page.candidate || {}).base || (page.candidate || {}).base_model || "Unknown"
                            }
                            VaultUi.Rule {}
                            ModelUi.Fact {
                                label: "Engine"
                                value: "llama.cpp"
                            }
                            VaultUi.Rule {}
                            ModelUi.Fact {
                                label: "Format"
                                value: String((page.candidate || {}).source_format || (page.candidate || {}).format || "Unknown").toUpperCase()
                            }
                            VaultUi.Rule {}
                            ModelUi.Fact {
                                label: "Revision"
                                value: String((page.candidate || {}).revision || "").slice(0, 12) || "Unknown"
                            }
                            VaultUi.Rule {}
                            ModelUi.Fact {
                                label: "Download size"
                                value: vault.size((page.candidate || {}).bytes || (page.candidate || {}).size) || "Unknown"
                            }
                        }
                    }
                    ModelUi.Panel {
                        LibraryMemory {
                            anchors.fill: parent
                            vault: page.vault
                        }
                    }
                }
            }
        }
    }
}
