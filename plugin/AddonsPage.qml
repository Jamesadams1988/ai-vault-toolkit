import QtQuick
import QtQuick.Layouts
import "style"

ColumnLayout {
    id: page
    required property var vault
    readonly property var base: vault.adapterBase || {}
    readonly property bool localBase: vault.adapterLocal
    readonly property var saved: localBase ? vault.options.adapters || [] : []
    readonly property var engine: localBase ? (vault.options.engines || []).find(e => e.id === "llama") || {} : {}
    readonly property var localModel: localBase ? vault.library.find(m => m.id === base.id) || {} : {}
    readonly property var candidate: saved.find(a => key(a) === selectedKey) || vault.addonResults.find(a => key(a) === selectedKey) || null
    readonly property bool localAdapter: !!candidate && saved.some(a => key(a) === selectedKey)
    readonly property var measured: candidate && candidate.selected && engine.recipe?.profile?.adapter === candidate.id ? engine.recipe : null
    readonly property string sourceRepo: base.repo || (localBase ? vault.options.source_repo : "") || ""
    readonly property string sourceRevision: base.revision || (localBase ? vault.options.source_revision : "") || ""
    readonly property string sourceFile: base.file || (localBase ? vault.options.source_file : "") || ""
    readonly property string sourceKey: vault.page === "addons" && sourceRepo && sourceRevision ? JSON.stringify([sourceRepo, sourceRevision, sourceFile]) : ""
    property var baseInfo: ({})
    function inspectArgs() {
        const args = ["inspect-hub", "--repo", sourceRepo, "--revision", sourceRevision];
        if (sourceFile)
            args.push("--file", sourceFile);
        return args;
    }
    onSourceKeyChanged: {
        baseInfo = ({});
        if (sourceKey)
            baseJob.request(inspectArgs());
    }
    VaultRequest {
        id: baseJob
        controller: vault.controller
        failureText: "Base model card unavailable."
        onFinished: (data, error) => {
            if (page.sourceKey && JSON.stringify(job.command.slice(3)) === JSON.stringify(page.inspectArgs()))
                page.baseInfo = error ? ({}) : data;
        }
    }
    property string selectedKey: ""
    property string format: ""
    readonly property var browsing: {
        const keys = new Set(saved.map(a => key(a)));
        return saved.concat(vault.addonResults.filter(r => !keys.has(key(r)))).filter(r => !format || (r.source_format || r.format) === format);
    }
    readonly property bool wide: width >= 740
    readonly property string baseKey: [base.id || "", base.repo || "", base.revision || ""].join(":")
    onBaseKeyChanged: {
        selectedKey = "";
        format = "";
    }
    function key(a) {
        return a.repo && a.file ? a.repo + "/" + a.file + "@" + a.revision : a.id || "";
    }
    function download() {
        if (!localBase || !candidate || candidate.downloadable === false)
            return;
        vault.act(["add-adapter", base.id].concat(vault.assetArgs(candidate)), "Downloading adapter…");
    }
    function attach() {
        if (!localAdapter || !localBase)
            return;
        vault.act(["use-adapter", base.id, candidate.selected ? "--none" : candidate.id], "Updating adapter…");
    }
    spacing: 6
    RowLayout {
        Layout.fillWidth: true
        VaultUi.Action {
            text: vault.adapterOrigin === "find" ? "‹ Back to Find" : "‹ Back to My models"
            onClicked: vault.backFromAdapters()
        }
        VaultUi.Section {
            Layout.fillWidth: true
            text: "LoRA adapters"
            font.pixelSize: 20
        }
    }
    VaultUi.Label {
        Layout.fillWidth: true
        wrapMode: Text.WrapAnywhere
        text: "Base model   " + (base.name || base.repo || base.id || "Choose a model")
        font.bold: true
    }
    RowLayout {
        Layout.fillWidth: true
        VaultUi.Search {
            Layout.fillWidth: true
            implicitHeight: 32
            text: vault.addonText
            placeholderText: "Search adapters for this base"
            Accessible.name: placeholderText
            onTextEdited: {
                vault.addonText = text;
                vault.browsed = false;
                vault.addonResults = [];
                vault.addonError = "";
            }
            onAccepted: vault.browseAddons()
        }
        VaultUi.Action {
            text: "Search"
            primary: true
            onClicked: vault.browseAddons()
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 5
        DiscoveryChoice {
            field: "Adapter sort"
            choices: [["Most downloaded", "downloads"], ["Most liked", "likes"], ["Trending", "trendingScore"], ["Recently updated", "lastModified"]]
            currentValue: vault.adapterSort
            onPicked: value => {
                vault.adapterSort = value;
                vault.browseAddons();
            }
        }
        DiscoveryChoice {
            field: "Adapter format"
            choices: [["All formats", ""], ["GGUF LoRA", "gguf"], ["PEFT LoRA", "safetensors"]]
            currentValue: page.format
            onPicked: value => {
                page.format = value;
                page.selectedKey = "";
            }
        }
    }
    VaultUi.Rule {}
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 9
        PaneOrder { scope:"addons.columns"; panes:[adapterFiles,inspect]; titles:["Adapters","Compatibility"] }
        ColumnLayout {
            id: adapterFiles
            visible: page.wide || !page.candidate
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 4
            VaultUi.Section {
                text: vault.loadingAddons ? "Searching Hugging Face…" : page.browsing.length + (page.browsing.length === 1 ? " adapter file" : " adapter files")
            }
            VaultUi.Hint {
                visible: !!vault.addonError || (!vault.loadingAddons && !page.browsing.length)
                Layout.fillWidth: true
                text: vault.addonError || (vault.browsed ? "No verified LoRA matches in these results." : "Search for adapters tied to this exact base model.")
            }
            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 3
                model: page.browsing
                delegate: Item {
                    id: item
                    required property var modelData
                    width: list.width
                    implicitHeight: body.implicitHeight + 12
                    Accessible.role: Accessible.Button
                    Accessible.name: "Inspect " + (modelData.name || modelData.file || modelData.id)
                    Accessible.onPressAction: page.selectedKey = page.key(modelData)
                    activeFocusOnTab: true
                    Keys.onReturnPressed: page.selectedKey = page.key(modelData)
                    Surface {
                        anchors.fill: parent
                        radius: 6
                        tint: page.key(item.modelData) === page.selectedKey ? Theme.cyan : Theme.line
                        emphasis: .5
                    }
                    RowLayout {
                        id: body
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            margins: 8
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            VaultUi.Label {
                                Layout.fillWidth: true
                                text: item.modelData.file || item.modelData.name || item.modelData.id
                                wrapMode: Text.WrapAnywhere
                                font.bold: true
                            }
                            VaultUi.Hint {
                                Layout.fillWidth: true
                                wrapMode: Text.WrapAnywhere
                                text: [item.modelData.repo, (item.modelData.format || "").toUpperCase(), vault.size(item.modelData.bytes), item.modelData.selected ? "Attached" : ""].filter(Boolean).join(" · ")
                            }
                        }
                        VaultUi.Action {
                            text: "Inspect"
                            onClicked: page.selectedKey = page.key(item.modelData)
                        }
                    }
                    TapHandler {
                        onTapped: page.selectedKey = page.key(item.modelData)
                    }
                }
            }
        }
        VaultUi.Scroller {
            id: inspect
            visible: page.wide || !!page.candidate
            Layout.fillWidth: !page.wide
            Layout.preferredWidth: page.wide ? Math.min(435, page.width * .41) : page.width
            Layout.fillHeight: true
            ColumnLayout {
                width: inspect.availableWidth
                spacing: 6
                VaultUi.Action {
                    visible: !page.wide
                    text: "Back to results"
                    onClicked: page.selectedKey = ""
                }
                VaultUi.Section {
                    Layout.fillWidth: true
                    text: page.candidate?.name || "Adapter details"
                    wrapMode: Text.WrapAnywhere
                    font.pixelSize: 17
                }
                VaultUi.Hint {
                    visible: !page.candidate
                    Layout.fillWidth: true
                    text: "Select a file to inspect its base, format, and memory requirements."
                }
                ModelUi.Fact {
                    visible: !!page.candidate
                    label: "Declared base"
                    value: page.candidate?.base_model || page.candidate?.base || "Not published"
                }
                ModelUi.Fact {
                    visible: !!page.candidate
                    label: "Pinned revision"
                    value: String(page.candidate?.revision || "").slice(0, 12) || "Unavailable"
                }
                ModelUi.Fact {
                    visible: !!page.candidate
                    label: "Download"
                    value: vault.size(page.candidate?.bytes) || "Unmeasured"
                }
                VaultUi.Hint {
                    visible: !!page.candidate
                    Layout.fillWidth: true
                    text: page.candidate?.reason || (page.candidate?.format === "gguf" ? "GGUF LoRA header verified." : "PEFT LoRA export.")
                }
                VaultUi.Rule {}
                ModelUi.Fact {
                    label: "Base context limit"
                    value: page.baseInfo.context_length ? Number(page.baseInfo.context_length).toLocaleString(Qt.locale(), "f", 0) + " tokens" : "Not published"
                }
                ModelUi.Fact {
                    label: "Ideal base decode"
                    value: page.baseInfo.estimated_tps ? page.baseInfo.estimated_tps + " tok/s · bandwidth estimate" : "Unavailable for this model / device"
                }
                ModelUi.Fact {
                    label: "Base memory budget"
                    value: vault.formatMemory(page.localModel.budget_mib)
                }
                ModelUi.Fact {
                    label: "With adapter"
                    value: page.measured ? vault.formatMemory(page.measured.profile.gpu_required_mib) : "Needs combined fit check"
                }
                ModelUi.Fact {
                    label: "Tested decode"
                    value: page.measured?.measurement?.tokens_per_second ? Number(page.measured.measurement.tokens_per_second).toFixed(1) + " tok/s" : "No combined measurement"
                }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    text: "Combined speed depends on adapter operations, context and engine. Measure the attached configuration on this device."
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 5
                    VaultUi.Action {
                        visible: !!page.candidate && page.localBase && !page.localAdapter
                        text: "Download"
                        primary: true
                        enabled: !vault.working && page.candidate?.downloadable !== false
                        onClicked: page.download()
                    }
                    VaultUi.Action {
                        visible: page.localAdapter
                        text: page.candidate?.selected ? "Detach" : "Attach"
                        enabled: !vault.working && page.candidate?.verified !== false
                        onClicked: page.attach()
                    }
                    VaultUi.Action {
                        visible: page.localAdapter
                        text: "Attach and optimize"
                        enabled: !!page.engine.can_optimize && !vault.working && page.candidate?.verified !== false
                        onClicked: {
                            if (page.candidate.selected)
                                vault.act(["optimize", page.base.id, "--engine", "llama"], "Testing the adapter configuration…");
                            else
                                vault.attachAndOptimize(page.base.id, page.candidate.id);
                        }
                    }
                }
                VaultUi.Hint {
                    visible: !page.localBase
                    Layout.fillWidth: true
                    text: "Download the base model from Find before attaching an adapter."
                }
                VaultUi.Rule {}
                LibraryMemory {
                    visible: page.wide
                    Layout.fillWidth: true
                    vault: page.vault
                }
            }
        }
    }
}
