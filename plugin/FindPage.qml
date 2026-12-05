import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: page
    required property var vault
    property string selection: ""
    readonly property bool wide: width >= 720
    readonly property var selected: vault.finding ? null : vault.results.find(m => key(m) === selection) || vault.results[0] || null
    readonly property var hardware: vault.inventory.hardware || {}
    spacing: Theme.compact ? 7 : 12

    function key(row) {
        return row.repo ? row.repo + "/" + row.file + "@" + row.revision : row.id;
    }
    function action(row) {
        if (row.ready)
            vault.manage(row.id);
        else
            vault.download(row);
    }
    function actionLabel(row) {
        return vault.t(row.ready ? "manage" : row.downloadable === false ? "unavailable" : "download");
    }
    function canAct(row) {
        return row.ready || (!vault.working && row.downloadable !== false);
    }

    GridLayout {
        columns: page.width >= 840 ? 4 : 2
        columnSpacing: 9
        rowSpacing: 5
        Layout.fillWidth: true
        ModelUi.Title {
            Layout.columnSpan: page.width >= 840 ? 1 : 2
            Layout.preferredWidth: page.width >= 840 ? 345 : 1
            title: "Find a model."
            subtitle: "Discover models that fit this computer."
        }
        LibraryMetric {
            symbol: "find"
            tint: Theme.amber
            value: vault.source === "hub" ? "Hugging Face" : "Vault catalog"
            label: "Model source"
        }
        LibraryMetric {
            symbol: "memory"
            tint: Theme.cyan
            value: vault.formatMemory((vault.inventory.capacity || {}).available_mib)
            label: "Available memory"
        }
        LibraryMetric {
            visible: page.width >= 840
            symbol: "addons"
            tint: Theme.violet
            value: vault.size(page.hardware.disk_free_bytes) || "Unknown"
            label: "Storage free"
        }
    }
    ModelUi.Panel {
        ColumnLayout {
            anchors.fill: parent
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                VaultUi.Search {
                    Layout.fillWidth: true
                    text: vault.findText
                    placeholderText: vault.t(vault.source === "hub" ? "hubSearch" : "catalogSearch")
                    Accessible.name: placeholderText
                    onTextEdited: vault.editFind(text)
                    onAccepted: vault.search()
                }
                VaultUi.Action {
                    visible: vault.source === "hub"
                    text: vault.t("search")
                    primary: true
                    onClicked: vault.search()
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                VaultUi.Action {
                    text: vault.t("catalog")
                    selected: vault.source === "catalog"
                    onClicked: vault.selectSource("catalog")
                }
                VaultUi.Action {
                    text: "Hugging Face"
                    selected: vault.source === "hub"
                    onClicked: vault.selectSource("hub")
                }
                VaultUi.Action {
                    text: vault.t("larger")
                    selected: vault.larger
                    onClicked: {
                        vault.larger = !vault.larger;
                        vault.search();
                    }
                }
                VaultUi.Action {
                    visible: vault.larger && !(vault.source === "hub" && vault.findText.toLowerCase() === "strata")
                    text: vault.t("findStrata")
                    onClicked: vault.findStrata()
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 12
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            RowLayout {
                Layout.fillWidth: true
                VaultUi.Section {
                    Layout.fillWidth: true
                    text: vault.t(vault.larger ? "allResults" : "fitResults")
                }
                VaultUi.Hint {
                    visible: !vault.finding
                    text: vault.results.length + (vault.results.length === 1 ? " file" : " files")
                }
            }
            VaultUi.Scroller {
                id: list
                ColumnLayout {
                    width: list.availableWidth
                    spacing: 6
                    VaultUi.Hint {
                        Layout.fillWidth: true
                        visible: vault.finding || !vault.results.length
                        text: vault.finding ? vault.t("searching") : vault.findError || (!vault.findSubmitted ? vault.t("pressSearch") : vault.t("noResults"))
                    }
                    VaultUi.Action {
                        visible: !!vault.findError && !vault.finding
                        text: vault.t("retry")
                        onClicked: vault.search()
                    }
                    Repeater {
                        model: vault.finding ? [] : vault.results
                        ModelUi.Panel {
                            id: result
                            required property var modelData
                            readonly property var row: modelData
                            readonly property string name: row.name || row.file || row.id
                            readonly property bool active: !!page.selected && page.key(row) === page.key(page.selected)
                            tint: vault.modelColor(row.id || row.repo)
                            highlighted: active
                            ColumnLayout {
                                anchors.fill: parent
                                spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    ModelUi.Badge {
                                        label: Format.badge(result.name, result.row.kind)
                                        tint: result.tint
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        VaultUi.Label {
                                            text: result.name
                                            font.weight: Font.DemiBold
                                            Layout.fillWidth: true
                                            maximumLineCount: 2
                                            elide: Text.ElideMiddle
                                        }
                                        VaultUi.Hint {
                                            text: [vault.kind(result.row.kind), (vault.size(result.row.bytes) || "Size unknown") + " on disk"].join("  ·  ")
                                            Layout.fillWidth: true
                                        }
                                    }
                                    VaultUi.Action {
                                        visible: page.wide
                                        text: "Inspect"
                                        selected: result.active
                                        onClicked: page.selection = page.key(result.row)
                                    }
                                    VaultUi.Action {
                                        visible: !page.wide || result.active
                                        text: page.actionLabel(result.row)
                                        enabled: page.canAct(result.row)
                                        onClicked: page.action(result.row)
                                    }
                                }
                                VaultUi.Hint {
                                    Layout.fillWidth: true
                                    color: Theme.cyan
                                    text: result.row.fit_label || "Fit estimate unavailable"
                                }
                                VaultUi.Hint {
                                    visible: !page.wide
                                    Layout.fillWidth: true
                                    text: result.row.reason || ""
                                }
                            }
                        }
                    }
                }
            }
        }
        ModelUi.Panel {
            id: inspector
            visible: page.wide
            Layout.fillWidth: false
            Layout.preferredWidth: Math.min(360, page.width * 0.32)
            Layout.alignment: Qt.AlignTop
            readonly property var row: page.selected || {}
            tint: row.name ? vault.modelColor(row.id || row.repo) : Theme.line
            highlighted: !!row.name
            ColumnLayout {
                anchors.fill: parent
                spacing: 10
                VaultUi.Section {
                    text: "Compatibility"
                }
                VaultUi.Label {
                    text: inspector.row.name || "Select a model"
                    Layout.fillWidth: true
                    font.bold: true
                    maximumLineCount: 3
                    elide: Text.ElideMiddle
                }
                VaultUi.Label {
                    visible: !!inspector.row.fit_label
                    text: inspector.row.fit_label || ""
                    color: Theme.cyan
                    Layout.fillWidth: true
                }
                VaultUi.Hint {
                    text: inspector.row.reason || "Search results include an estimate for a starter workload."
                    Layout.fillWidth: true
                }
                VaultUi.Rule {}
                ModelUi.Fact {
                    label: "Download size"
                    value: vault.size(inspector.row.bytes) || "Unknown"
                }
                ModelUi.Fact {
                    label: "Model drive free"
                    value: vault.size(page.hardware.disk_free_bytes) || "Unknown"
                }
                ModelUi.Fact {
                    label: "File format"
                    value: String(inspector.row.format || "Unknown").toUpperCase()
                }
                ModelUi.Fact {
                    visible: !!inspector.row.revision
                    label: "Pinned revision"
                    value: String(inspector.row.revision || "").slice(0, 12)
                }
                VaultUi.Hint {
                    visible: !!inspector.row.repo
                    text: inspector.row.repo || ""
                    Layout.fillWidth: true
                    wrapMode: Text.WrapAnywhere
                }
                VaultUi.Rule {}
                VaultUi.Section {
                    text: "Capacity now"
                }
                CapacityGauge {
                    vault: page.vault
                    compact: true
                    Layout.fillWidth: true
                }
                VaultUi.Hint {
                    text: "Loading uses the measured runtime budget for your selected engine."
                    Layout.fillWidth: true
                }
            }
        }
    }
}
