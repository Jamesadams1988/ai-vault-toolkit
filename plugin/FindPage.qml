import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelTasks.js" as Tasks

ColumnLayout {
    id: page
    required property var vault
    property string selectedKey: ""
    property string selectedFile: ""
    readonly property bool wide: width >= 710
    readonly property var categories: Tasks.choices
    readonly property var sorts: [["Most downloaded", "downloads"], ["Most liked", "likes"], ["Trending", "trendingScore"], ["Recently updated", "lastModified"]]
    readonly property var groups: {
        const grouped = new Map();
        for (const row of vault.results) {
            const key = row.repo || row.id || row.name;
            if (!grouped.has(key))
                grouped.set(key, {
                    key: key,
                    title: row.source === "hub" ? row.repo : row.name,
                    files: []
                });
            grouped.get(key).files.push(row);
        }
        return Array.from(grouped.values());
    }
    readonly property var group: groups.find(g => g.key === selectedKey) || null
    readonly property var row: group ? group.files.find(f => f.file === selectedFile) || group.files[0] : null
    readonly property string revisionKey: row && row.repo && row.revision ? JSON.stringify([row.repo, row.revision, row.file || ""]) : ""
    property var details: ({})
    property string detailsError: ""
    property var fineTunes: []
    property bool viewedTunes: false
    property string tunesError: ""
    spacing: 5

    function selectGroup(item) {
        selectedFile = item.files[0].file || "";
        selectedKey = item.key;
    }
    function inspectArgs() {
        if (!revisionKey)
            return [];
        const args = ["inspect-hub", "--repo", row.repo, "--revision", row.revision];
        if (row.file)
            args.push("--file", row.file);
        return args;
    }
    onRevisionKeyChanged: {
        details = {};
        detailsError = "";
        viewedTunes = false;
        fineTunes = [];
        tunesError = "";
        const args = inspectArgs();
        if (args.length)
            inspectJob.request(args);
    }
    Connections {
        target: vault
        function onFindSubmittedChanged() {
            if (!vault.findSubmitted)
                page.selectedKey = "";
        }
    }
    VaultRequest {
        id: inspectJob
        controller: vault.controller
        failureText: "Model card unavailable."
        onFinished: (data, error) => {
            if (JSON.stringify(job.command.slice(3)) !== JSON.stringify(page.inspectArgs()))
                return;
            page.details = error ? {} : data;
            page.detailsError = error;
        }
    }
    VaultRequest {
        id: relatedJob
        controller: vault.controller
        failureText: "Could not read related models."
        onFinished: (data, error) => {
            if (job.command[4] !== page.details.base || !page.viewedTunes)
                return;
            page.fineTunes = data.results || [];
            page.tunesError = error;
        }
    }
    RowLayout {
        Layout.fillWidth: true
        VaultUi.Section {
            text: "Find models"
            font.pixelSize: 20
        }
        Item {
            Layout.fillWidth: true
        }
        VaultUi.Action {
            text: "Hugging Face"
            selected: vault.source === "hub"
            onClicked: vault.selectSource("hub")
        }
        VaultUi.Action {
            text: vault.t("catalog")
            selected: vault.source === "catalog"
            onClicked: vault.selectSource("catalog")
        }
    }
    RowLayout {
        Layout.fillWidth: true
        VaultUi.Search {
            Layout.fillWidth: true
            implicitHeight: 32
            text: vault.findText
            placeholderText: vault.t(vault.source === "hub" ? "hubSearch" : "catalogSearch")
            Accessible.name: placeholderText
            onTextEdited: vault.editFind(text)
            onAccepted: vault.search()
        }
        VaultUi.Action {
            text: "Search"
            primary: true
            onClicked: vault.search()
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 5
        DiscoveryChoice {
            visible: vault.source === "hub"
            id: taskChoice
            multiple: true
            field: "Task"
            choices: page.categories
            currentValue: vault.findFilters.task || ""
            onPicked: value => vault.setFindFilter("task", value)
        }
        DiscoveryChoice {
            visible: vault.source === "hub"
            field: "Sort"
            choices: page.sorts
            currentValue: vault.findFilters.sort || "downloads"
            onPicked: value => vault.setFindFilter("sort", value)
        }
        VaultUi.Action {
            text: "Fits graphics memory"
            selected: !vault.larger
            onClicked: {
                vault.larger = !vault.larger;
                vault.search();
            }
        }
        VaultUi.Action {
            id: advancedButton
            visible: vault.source === "hub"
            text: "Filters"
            selected: advancedPopup.opened || !!(vault.findFilters.library || vault.findFilters.license || vault.findFilters.author || vault.findFilters.language)
            onClicked: advancedPopup.opened ? advancedPopup.close() : advancedPopup.open()
            onVisibleChanged: if (!visible) advancedPopup.close()
            Controls.Popup {
                id: advancedPopup
                property string library: ""
                property string license: ""
                y: advancedButton.height + 3
                width: Math.min(page.width - 12, 380)
                implicitHeight: advancedBody.implicitHeight + topPadding + bottomPadding
                focus: true
                margins: 6
                padding: 11
                closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutsideParent
                onAboutToShow: {
                    library = vault.findFilters.library || ""
                    license = vault.findFilters.license || ""
                    publisher.text = vault.findFilters.author || ""
                    language.text = vault.findFilters.language || ""
                }
                background: Rectangle { color: Theme.panel; radius: 8; border.color: Theme.line }
                contentItem: ColumnLayout {
                    id: advancedBody
                    spacing: 6
                    VaultUi.Section { text: "Search filters" }
                    RowLayout {
                        Layout.fillWidth: true
                        DiscoveryChoice {
                            Layout.fillWidth: true; field: "Library"
                            choices: [["All libraries", ""], ["GGUF", "gguf"], ["Transformers", "transformers"], ["Diffusers", "diffusers"], ["MLX", "mlx"], ["PEFT", "peft"]]
                            currentValue: advancedPopup.library
                            onPicked: value => advancedPopup.library = value
                        }
                        DiscoveryChoice {
                            Layout.fillWidth: true; field: "License"
                            choices: [["All licenses", ""], ["Apache 2.0", "apache-2.0"], ["MIT", "mit"], ["OpenRAIL", "openrail"], ["CC BY 4.0", "cc-by-4.0"]]
                            currentValue: advancedPopup.license
                            onPicked: value => advancedPopup.license = value
                        }
                    }
                    VaultUi.Search { id: publisher; Layout.fillWidth: true; implicitHeight: 32; placeholderText: "Publisher" }
                    VaultUi.Search { id: language; Layout.fillWidth: true; implicitHeight: 32; placeholderText: "Language code"; onAccepted: applyButton.clicked() }
                    RowLayout {
                        Layout.fillWidth: true
                        VaultUi.Action {
                            text: "Clear filters"; quiet: true
                            onClicked: { advancedPopup.library = ""; advancedPopup.license = ""; publisher.clear(); language.clear() }
                        }
                        Item { Layout.fillWidth: true }
                        VaultUi.Action {
                            id: applyButton
                            text: "Apply filters"; primary: true
                            onClicked: {
                                vault.findFilters = Object.assign({}, vault.findFilters, {
                                    library: advancedPopup.library, license: advancedPopup.license,
                                    author: publisher.text.trim(), language: language.text.trim()
                                })
                                advancedPopup.close()
                                vault.search()
                            }
                        }
                    }
                }
            }
        }
        VaultUi.Action {
            visible: vault.larger && vault.findText.toLowerCase() !== "strata"
            text: vault.t("findStrata")
            onClicked: vault.findStrata()
        }
    }
    VaultUi.Rule {}
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 9
        PaneOrder {
            scope: "find.columns"; panes: [resultPane,info]; titles: ["Matches","Model inspection"]
        }
        ColumnLayout {
            id: resultPane
            visible: page.wide || !page.row
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                VaultUi.Section {
                    Layout.fillWidth: true
                    text: vault.finding ? "Searching…" : !vault.findSubmitted ? "Explore Hugging Face" : page.groups.length + (page.groups.length === 1 ? " model" : " models")
                }
                VaultUi.Action {
                    visible: vault.source === "hub" && vault.findSubmitted && !vault.finding && vault.findLimit < 32 && !vault.findText.includes("/")
                    text: "Search more repositories"
                    onClicked: vault.search(vault.findLimit + 8)
                }
            }
            Flow {
                visible: !vault.findSubmitted && vault.source === "hub"
                Layout.fillWidth: true
                spacing: 5
                VaultUi.Action { text: "Choose tasks"; glyph: "find"; onClicked: taskChoice.openMenu() }
                VaultUi.Action { text: "Trending models"; onClicked: vault.setFindFilter("sort","trendingScore") }
                VaultUi.Action { text: "Recently updated models"; onClicked: vault.setFindFilter("sort","lastModified") }
            }
            VaultUi.Hint {
                Layout.fillWidth: true
                visible: !vault.finding && vault.findSubmitted && !page.groups.length
                text: vault.findError || (vault.larger ? "No matching models in these results." : "No matches fit the current graphics memory. Clear the fit filter to see more models.")
            }
            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 3
                model: vault.finding ? [] : page.groups
                delegate: Item {
                    id: item
                    required property var modelData
                    width: list.width
                    implicitHeight: rowText.implicitHeight + 14
                    Accessible.role: Accessible.Button
                    Accessible.name: "Inspect " + modelData.title
                    Accessible.onPressAction: page.selectGroup(modelData)
                    activeFocusOnTab: true
                    Keys.onReturnPressed: page.selectGroup(modelData)
                    Surface {
                        anchors.fill: parent
                        radius: 6
                        tint: page.selectedKey === item.modelData.key ? Theme.cyan : Theme.line
                        emphasis: page.selectedKey === item.modelData.key ? .8 : .30
                    }
                    RowLayout {
                        id: rowText
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            margins: 9
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            VaultUi.Label {
                                Layout.fillWidth: true
                                text: item.modelData.title
                                wrapMode: Text.WrapAnywhere
                                font.bold: true
                            }
                            VaultUi.Hint {
                                Layout.fillWidth: true
                                text: [item.modelData.files.length > 1 ? item.modelData.files.length + " files" : vault.size(item.modelData.files[0].bytes), item.modelData.files[0].fit_label].filter(Boolean).join("  ·  ")
                            }
                        }
                        VaultUi.Action {
                            text: "Inspect"
                            onClicked: page.selectGroup(item.modelData)
                        }
                    }
                    TapHandler {
                        onTapped: page.selectGroup(item.modelData)
                    }
                }
            }
        }
        VaultUi.Scroller {
            id: info
            visible: !!page.row
            Layout.fillHeight: true
            Layout.fillWidth: !page.wide
            Layout.preferredWidth: page.wide ? Math.min(460, page.width * .43) : page.width
            ColumnLayout {
                width: info.availableWidth
                spacing: 6
                VaultUi.Action {
                    visible: !page.wide
                    text: "Back to results"
                    onClicked: page.selectedKey = ""
                }
                VaultUi.Section {
                    Layout.fillWidth: true
                    text: page.group?.title || ""
                    wrapMode: Text.WrapAnywhere
                    font.pixelSize: 17
                }
                DiscoveryChoice {
                    visible: (page.group?.files || []).length > 1
                    field: "File"
                    Layout.fillWidth: true
                    choices: (page.group?.files || []).map(r => [r.file || r.name, r.file || ""])
                    currentValue: page.row?.file || ""
                    onPicked: value => page.selectedFile = value
                }
                VaultUi.Hint {
                    visible: !!page.row?.file
                    Layout.fillWidth: true
                    wrapMode: Text.WrapAnywhere
                    text: page.row?.file || ""
                }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    text: page.row?.reason || ""
                }
                Image {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 145
                    source: page.details.preview || ""
                    visible: status === Image.Ready
                    sourceSize.width: 550
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    Accessible.name: "Publisher's model-card preview"
                }
                VaultUi.Hint {
                    visible: inspectJob.busy || !!page.detailsError || (!!page.details.repo && !page.details.preview)
                    text: inspectJob.busy ? "Reading model card…" : (page.detailsError || "No supported preview image in this revision.")
                    Layout.fillWidth: true
                }
                ModelUi.Fact {
                    label: "Download"
                    value: vault.size(page.row?.bytes) || "Unknown"
                }
                ModelUi.Fact {
                    label: "Maximum context"
                    value: page.details.context_length || page.row?.context_length ? Number(page.details.context_length || page.row.context_length).toLocaleString(Qt.locale(), "f", 0) + " tokens" : "Not published"
                }
                ModelUi.Fact {
                    label: "Ideal decode estimate"
                    value: page.details.estimated_tps ? page.details.estimated_tps + " tok/s" : "Unavailable for this model / device"
                }
                VaultUi.Hint {
                    visible: !!page.details.estimated_tps
                    Layout.fillWidth: true
                    text: (page.details.device || "GPU") + " · " + page.details.bandwidth_gbs + " GB/s ÷ file size. Assumes one dense weight pass per token, fully GPU-resident."
                }
                ModelUi.Fact {
                    label: "Measured decode"
                    readonly property var measured: (vault.inventory.instances || []).find(i => page.row?.id && i.model === page.row.id && i.usage?.decode_tps > 0)
                    value: measured ? Number(measured.usage.decode_tps).toFixed(1) + " tok/s · live" : "No active measurement"
                }
                ModelUi.Fact {
                    label: "Quantizations"
                    value: (page.details.quantizations || []).join(" · ") || "Not published"
                }
                ModelUi.Fact {
                    visible: !!page.details.license
                    label: "License"
                    value: page.details.license || ""
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 5
                    VaultUi.Action {
                        text: page.row?.ready ? "Use model" : "Download"
                        primary: true
                        enabled: !!page.row && (page.row.ready || (!vault.working && page.row.downloadable !== false && page.row.fits !== false))
                        onClicked: page.row.ready ? vault.manage(page.row.id) : vault.download(page.row)
                    }
                    VaultUi.Action {
                        text: "LoRA adapters"
                        visible: !!(page.row?.id || page.row?.repo)
                        onClicked: vault.openAdapters(page.row, "find")
                    }
                    VaultUi.Action {
                        text: "Fine-tunes"
                        visible: !!page.details.base
                        onClicked: {
                            page.viewedTunes = true;
                            page.fineTunes = [];
                            relatedJob.request(["related-models", page.details.base]);
                        }
                    }
                    VaultUi.Action {
                        text: "Model card"
                        visible: !!page.details.repo
                        onClicked: Qt.openUrlExternally("https://huggingface.co/" + page.details.repo + "/blob/" + page.details.revision + "/README.md")
                    }
                }
                VaultUi.Hint {
                    visible: page.viewedTunes
                    text: relatedJob.busy ? "Finding related models…" : page.tunesError || (page.fineTunes.length ? "Publisher-declared fine-tunes" : "No fine-tunes declared for this base.")
                    Layout.fillWidth: true
                }
                Repeater {
                    model: page.fineTunes
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        VaultUi.Label {
                            Layout.fillWidth: true
                            text: parent.modelData.repo
                            wrapMode: Text.WrapAnywhere
                        }
                        VaultUi.Action {
                            text: "Find model"
                            onClicked: {
                                vault.findText = parent.modelData.repo;
                                vault.findFilters = {
                                    sort: "downloads"
                                };
                                vault.source = "hub";
                                vault.larger = true;
                                page.selectedKey = "";
                                vault.search();
                            }
                        }
                    }
                }
            }
        }
    }
}
