import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: page
    required property var vault
    readonly property bool detail: vault.modelDetail && !!vault.selected
    readonly property bool wide: width >= 920
    readonly property var cap: vault.inventory.capacity || {}
    property string query: ""
    property string filter: "All"
    property string focusId: ""
    property string focusInstance: ""
    readonly property var filtered: vault.library.filter(m => {
        const matches = (m.name + " " + m.id).toLowerCase().includes(query.toLowerCase().trim());
        return matches && (filter !== "Running" || instancesFor(m.id).length > 0) && (filter !== "Needs fit check" || (!instancesFor(m.id).length && fitState(m) === "unknown"));
    })
    readonly property var current: filtered.find(m => m.id === focusId) || filtered[0] || {}
    readonly property var active: instancesFor(current.id)
    readonly property var instance: active.find(i => i.id === focusInstance) || active[0] || {}
    readonly property bool downloading: vault.working && !!vault.activity && vault.activity.toLowerCase().includes("download")
    function instancesFor(id) {
        return vault.runningModels.filter(i => i.model === id);
    }
    function fitState(model) {
        const states = (model.load_profiles || []).map(entry => (entry.preview || {}).state);
        if (states.includes("fits"))
            return "fits";
        if (states.length && states.every(state => state === "conflict"))
            return "conflict";
        return "unknown";
    }
    function engineName(id) {
        const row = (vault.inventory.harnesses || []).find(engine => engine.id === id);
        return row ? row.name : ({
                llama: "llama.cpp",
                ollama: "Ollama",
                speech: "Chatterbox"
            })[id] || id || "Unknown";
    }
    function select(m) {
        focusId = m.id;
        focusInstance = "";
    }
    function openInstance(inst) {
        vault.act(["open", inst.harness, "--instance", inst.id], vault.t("opening"));
    }
    function stopInstance(inst) {
        vault.act(["stop", "--instance", inst.id], vault.t("stopping"));
    }
    spacing: Theme.compact ? 6 : 10

    ModelDetail {
        id: detailView
        visible: page.detail
        vault: page.vault
        Layout.fillWidth: true
        Layout.fillHeight: true
    }
    VaultUi.Scroller {
        id: scroll
        visible: !page.detail
        ColumnLayout {
            width: scroll.availableWidth
            spacing: 10
            GridLayout {
                columns: page.wide ? 5 : 2
                columnSpacing: 9
                rowSpacing: 6
                Layout.fillWidth: true
                ModelUi.Title {
                    Layout.columnSpan: page.wide ? 1 : 2
                    Layout.preferredWidth: page.wide ? 365 : -1
                    title: "Your local model library."
                    subtitle: "Manage downloads, running instances, and model settings."
                }
                LibraryMetric {
                    value: vault.library.length + " models"
                    label: "Downloaded"
                    symbol: "capacity"
                    tint: Theme.violet
                }
                LibraryMetric {
                    value: vault.runningModels.length + " instances"
                    label: "Loaded"
                    symbol: "live"
                    tint: Theme.cyan
                }
                LibraryMetric {
                    value: vault.formatMemory(page.cap.available_mib)
                    label: "Available"
                    symbol: "memory"
                    tint: Theme.cyan
                }
                VaultUi.Action {
                    text: "Add model"
                    primary: true
                    Layout.fillWidth: true
                    Layout.preferredHeight: 45
                    onClicked: vault.go("find")
                }
            }
            ModelUi.Panel {
                padding: 9
                GridLayout {
                    anchors.fill: parent
                    columns: page.width > 680 ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 4
                    ColumnLayout {
                        spacing: 2
                        VaultUi.Section {
                            text: vault.poolTitle() + " capacity  ·  " + vault.formatMemory(page.cap.total_mib)
                            font.pixelSize: 15
                        }
                        VaultUi.Hint {
                            text: "Model budgets   " + vault.formatMemory(page.cap.budget_mib) + "     |     Reserve   " + vault.formatMemory(page.cap.reserve_mib)
                        }
                    }
                    CapacityGauge {
                        vault: page.vault
                        compact: true
                        richBar: true
                        showLegend: false
                        Layout.fillWidth: true
                    }
                }
            }
            GridLayout {
                columns: page.wide ? 2 : 1
                columnSpacing: 9
                rowSpacing: 8
                Layout.fillWidth: true
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: page.wide ? 63 : 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 10
                    ModelUi.Panel {
                        padding: Theme.compact ? 7 : 10
                        ColumnLayout {
                            id: table
                            anchors.fill: parent
                            spacing: 6
                            GridLayout {
                                Layout.fillWidth: true
                                columns: table.width > 560 ? 2 : 1
                                VaultUi.Search {
                                    Layout.fillWidth: true
                                    placeholderText: "Search downloaded models"
                                    Accessible.name: placeholderText
                                    onTextEdited: page.query = text
                                }
                                Flow {
                                    Layout.preferredWidth: table.width > 560 ? 305 : Math.min(table.width, 370)
                                    spacing: 4
                                    Repeater {
                                        model: ["All", "Running", "Needs fit check"]
                                        VaultUi.Action {
                                            required property string modelData
                                            text: modelData
                                            selected: page.filter === modelData
                                            onClicked: page.filter = modelData
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                visible: table.width >= 580
                                Layout.fillWidth: true
                                Layout.leftMargin: 12
                                Layout.rightMargin: 12
                                VaultUi.Hint {
                                    text: "Model"
                                    Layout.fillWidth: true
                                }
                                VaultUi.Hint {
                                    text: "Disk size"
                                    Layout.preferredWidth: 57
                                }
                                VaultUi.Hint {
                                    text: "Engine"
                                    Layout.preferredWidth: 68
                                }
                                VaultUi.Hint {
                                    text: "State"
                                    Layout.preferredWidth: 92
                                }
                                VaultUi.Hint {
                                    text: "Actions"
                                    Layout.preferredWidth: table.width >= 700 ? 142 : 82
                                }
                            }
                            VaultUi.Hint {
                                visible: !page.filtered.length
                                Layout.fillWidth: true
                                text: vault.loadingStatus && !vault.library.length ? vault.t("reading") : !vault.library.length ? vault.t("emptyLibrary") : "No downloaded models match these filters."
                            }
                            Repeater {
                                model: page.filtered
                                Item {
                                    id: row
                                    required property var modelData
                                    readonly property var current: page.instancesFor(modelData.id)
                                    readonly property string fitState: page.fitState(modelData)
                                    readonly property bool selected: page.current.id === modelData.id
                                    readonly property color tint: vault.modelColor(modelData.id)
                                    Layout.fillWidth: true
                                    implicitHeight: Theme.compact ? 50 : 60
                                    Surface {
                                        anchors.fill: parent
                                        tint: row.tint
                                        neutral: !row.selected
                                        emphasis: row.selected ? 0.94 : 0.35
                                        radius: 7
                                    }
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.margins: 7
                                        spacing: 8
                                        Item {
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            activeFocusOnTab: true
                                            Accessible.role: Accessible.Button
                                            Accessible.name: "Inspect " + row.modelData.name
                                            Keys.onSpacePressed: page.select(row.modelData)
                                            Keys.onReturnPressed: page.select(row.modelData)
                                            Accessible.onPressAction: page.select(row.modelData)
                                            TapHandler {
                                                onTapped: page.select(row.modelData)
                                            }
                                            RowLayout {
                                                anchors.fill: parent
                                                spacing: 9
                                                ModelUi.Badge {
                                                    label: Format.badge(row.modelData.name, row.modelData.kind)
                                                    tint: row.tint
                                                    diameter: Theme.compact ? 32 : 39
                                                }
                                                ColumnLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 2
                                                    VaultUi.Section {
                                                        Layout.fillWidth: true
                                                        text: row.modelData.name
                                                        maximumLineCount: 1
                                                        elide: Text.ElideRight
                                                        font.pixelSize: 15
                                                    }
                                                    VaultUi.Hint {
                                                        Layout.fillWidth: true
                                                        text: vault.kind(row.modelData.kind)
                                                        maximumLineCount: 1
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                        VaultUi.Label {
                                            visible: table.width >= 580
                                            Layout.preferredWidth: 57
                                            text: vault.size(row.modelData.bytes) || "Unknown"
                                            font.pixelSize: 12
                                        }
                                        VaultUi.Label {
                                            visible: table.width >= 580
                                            Layout.preferredWidth: 68
                                            text: page.engineName(row.current.length ? row.current[0].harness : row.modelData.engine)
                                            maximumLineCount: 1
                                            elide: Text.ElideRight
                                            font.pixelSize: 12
                                        }
                                        Item {
                                            visible: table.width >= 480
                                            Layout.preferredWidth: 92
                                            Layout.fillHeight: true
                                            ModelUi.Chip {
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                label: row.current.length ? "Running" : row.fitState === "fits" ? "Fits now" : row.fitState === "conflict" ? "Needs space" : "Fit check"
                                                tint: row.current.length || row.fitState === "fits" ? Theme.cyan : row.fitState === "conflict" ? Theme.red : Theme.amber
                                            }
                                        }
                                        VaultUi.Action {
                                            visible: table.width >= 700 && row.current.length > 0 && !!row.current[0].ready
                                            text: vault.t("open")
                                            primary: true
                                            Layout.preferredWidth: 57
                                            enabled: !vault.working && !!(row.current[0] || {}).harness
                                            onClicked: {
                                                page.select(row.modelData);
                                                page.openInstance(row.current[0]);
                                            }
                                        }
                                        Item {
                                            visible: table.width >= 700 && (!row.current.length || !row.current[0].ready)
                                            Layout.preferredWidth: 57
                                        }
                                        VaultUi.Action {
                                            text: vault.t("manage")
                                            glyph: "settings"
                                            Layout.preferredWidth: 92
                                            onClicked: {
                                                page.select(row.modelData);
                                                vault.manage(row.modelData.id);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    ModelUi.Panel {
                        RowLayout {
                            anchors.fill: parent
                            spacing: 12
                            NavGlyph {
                                symbol: "download"
                                ink: Theme.cyan
                                implicitWidth: 27
                                implicitHeight: 27
                            }
                            VaultUi.Section {
                                text: page.downloading ? vault.activity : "No downloads in progress"
                                Layout.fillWidth: true
                            }
                            VaultUi.Action {
                                text: "Browse models"
                                onClicked: vault.go("find")
                            }
                        }
                    }
                }
                ModelUi.Panel {
                    visible: !!page.current.id
                    Layout.fillWidth: true
                    Layout.preferredWidth: page.wide ? 37 : 1
                    Layout.alignment: Qt.AlignTop
                    tint: vault.modelColor(page.current.id)
                    highlighted: true
                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10
                            ModelUi.Badge {
                                label: Format.badge(page.current.name, page.current.kind)
                                tint: vault.modelColor(page.current.id)
                                diameter: 46
                            }
                            ColumnLayout {
                                spacing: 2
                                Layout.fillWidth: true
                                VaultUi.Section {
                                    Layout.fillWidth: true
                                    text: page.current.name || ""
                                    font.pixelSize: 19
                                }
                                VaultUi.Hint {
                                    text: vault.kind(page.current.kind)
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            LibraryReadout {
                                value: vault.formatMemory(page.current.budget_mib)
                                label: "budget"
                            }
                            LibraryReadout {
                                value: vault.formatMemory(page.instance.observed_mib)
                                label: "observed"
                            }
                            LibraryReadout {
                                value: page.instance.context ? String(page.instance.context) : "Unknown"
                                label: "context"
                            }
                            LibraryReadout {
                                value: page.engineName(page.instance.harness || page.current.engine)
                                label: "runtime"
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 5
                            Repeater {
                                model: page.active.length > 1 ? page.active : []
                                VaultUi.Action {
                                    required property var modelData
                                    text: modelData.id
                                    selected: page.instance.id === modelData.id
                                    onClicked: page.focusInstance = modelData.id
                                }
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            VaultUi.Action {
                                visible: !!page.instance.ready && !!page.instance.harness
                                primary: true
                                text: "Open app"
                                enabled: !vault.working
                                onClicked: page.openInstance(page.instance)
                            }
                            VaultUi.Action {
                                text: vault.t("optimize")
                                enabled: !!page.current.id && !vault.working
                                onClicked: vault.act(["optimize", page.current.id, "--engine", page.current.engine || "auto"], vault.t("optimizing"))
                            }
                            VaultUi.Action {
                                visible: !!page.instance.id
                                text: vault.t("stop")
                                glyph: "stop"
                                tint: Theme.red
                                selected: true
                                enabled: !vault.working
                                onClicked: page.stopInstance(page.instance)
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 8
                            VaultUi.Action {
                                text: "Files"
                                quiet: true
                                glyph: "file"
                                onClicked: {
                                    vault.manage(page.current.id);
                                    Qt.callLater(() => detailView.view = "Files");
                                }
                            }
                            VaultUi.Action {
                                visible: /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(page.current.source_repo || "")
                                text: "Model source"
                                quiet: true
                                onClicked: Qt.openUrlExternally("https://huggingface.co/" + page.current.source_repo)
                            }
                        }
                        VaultUi.Rule {}
                        LibraryMemory {
                            vault: page.vault
                        }
                    }
                }
            }
        }
    }
}
