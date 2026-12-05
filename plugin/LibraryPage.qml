import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelTasks.js" as Tasks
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
    readonly property var taskGroups: Tasks.groups(filtered)
    property var expandedTasks: ({})
    property var rowIds: []
    function isOpen(task) {
        if (expandedTasks[task] !== undefined) return expandedTasks[task]
        return taskGroups.length === 1 || !!query.trim() || filter !== "All"
    }
    function toggleTask(task) {
        expandedTasks = Object.assign({}, expandedTasks, { [task]: !isOpen(task) })
    }
    function syncRows() {
        const ids = []
        for (const group of taskGroups) {
            ids.push("#" + group.task)
            if (isOpen(group.task)) ids.push(...group.ids)
        }
        if (ids.length !== rowIds.length || ids.some((id,i) => id !== rowIds[i])) rowIds = ids
    }
    onQueryChanged: expandedTasks = ({})
    onFilterChanged: expandedTasks = ({})
    onExpandedTasksChanged: syncRows()
    onTaskGroupsChanged: syncRows()
    Component.onCompleted: syncRows()
    readonly property var current: filtered.find(m => m.id === focusId) || filtered.find(m => instancesFor(m.id).length) || filtered[0] || {}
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
    function inspect(m) {
        select(m)
        if (!wide) Qt.callLater(() => {
            const view = scroll.contentItem
            const top = modelInspector.mapToItem(libraryBody, 0, 0).y
            view.contentY = view.originY + Math.max(0, Math.min(top - 4, view.contentHeight - view.height))
        })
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
            id: libraryBody
            width: scroll.availableWidth
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                VaultUi.Section { text: "My models"; font.pixelSize: 19; Layout.fillWidth: true }
                VaultUi.Hint { text: page.filtered.length + (page.filtered.length === 1 ? " model" : " models") }
                VaultUi.Action { text: "Add model"; primary: true; onClicked: vault.go("find") }
            }
            GridLayout {
                columns: page.wide ? 2 : 1
                columnSpacing: 9
                rowSpacing: 8
                Layout.fillWidth: true
                PaneOrder {
                    scope: "library.columns"; panes: [modelPane,modelInspector]; titles: ["Models","Inspector"]
                }
                ColumnLayout {
                    id: modelPane
                    Layout.fillWidth: true
                    Layout.preferredWidth: page.wide ? 63 : 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 10
                    PaneOrder {
                        scope: "library.models"; panes: [catalogCard,downloadsCard]; titles: ["Task library","Downloads"]
                    }
                    ModelUi.Panel {
                        id: catalogCard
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
                            VaultUi.Hint {
                                visible: !page.filtered.length
                                Layout.fillWidth: true
                                text: vault.loadingStatus && !vault.library.length ? vault.t("reading") : !vault.library.length ? vault.t("emptyLibrary") : "No downloaded models match these filters."
                            }
                            ListView {
                                id: localModels
                                Layout.fillWidth: true
                                implicitHeight: Math.min(contentHeight, page.wide ? Math.max(230, scroll.height - 160) : 250)
                                clip: true
                                spacing: 3
                                boundsBehavior: Flickable.StopAtBounds
                                Controls.ScrollBar.vertical: Controls.ScrollBar { policy: localModels.contentHeight > localModels.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff }
                                model: page.rowIds
                                delegate: Item {
                                    id: row
                                    required property string modelData
                                    readonly property string task: modelData.startsWith("#") ? modelData.slice(1) : ""
                                    readonly property var record: vault.library.find(m => m.id === modelData) || {}
                                    readonly property var current: page.instancesFor(record.id)
                                    readonly property string fitState: page.fitState(record)
                                    readonly property bool selected: page.current.id === record.id
                                    readonly property color tint: vault.modelColor(record.id || "")
                                    width: localModels.width - (localModels.contentHeight > localModels.height ? 8 : 0)
                                    implicitHeight: task ? 35 : modelContents.implicitHeight + 12
                                    activeFocusOnTab: !task
                                    Accessible.ignored: !!task
                                    Accessible.role: Accessible.Button
                                    Accessible.name: "Model details for " + record.name
                                    Accessible.onPressAction: openDetails()
                                    Keys.onSpacePressed: openDetails()
                                    Keys.onReturnPressed: openDetails()
                                    function openDetails() {
                                        page.select(record)
                                        vault.manage(record.id)
                                    }
                                    Controls.Button {
                                        id: groupHeader
                                        visible: !!row.task
                                        anchors.fill: parent
                                        text: Tasks.label(row.task)
                                        Accessible.name: text + ", " + total + " models"
                                        Accessible.expandable: true
                                        Accessible.expanded: page.isOpen(row.task)
                                        readonly property int total: (page.taskGroups.find(g => g.task === row.task)?.ids || []).length
                                        onClicked: page.toggleTask(row.task)
                                        hoverEnabled: true
                                        background: Surface {
                                            radius: 5; neutral: !groupHeader.hovered && !groupHeader.visualFocus
                                            tint: groupHeader.visualFocus ? Theme.accent : Theme.line
                                        }
                                        contentItem: RowLayout {
                                            spacing: 8
                                            VaultUi.Label {
                                                text: page.isOpen(row.task) ? "▾" : "▸"
                                                color: Theme.accent; Layout.preferredWidth: 13
                                            }
                                            VaultUi.Section { Layout.fillWidth: true; text: groupHeader.text; font.pixelSize: 13 }
                                            VaultUi.Hint { text: groupHeader.total + (groupHeader.total === 1 ? " model" : " models") }
                                        }
                                    }
                                    Surface {
                                        visible: !row.task
                                        anchors.fill: parent; anchors.leftMargin: 10
                                        tint: row.tint
                                        neutral: !row.selected && !row.activeFocus
                                        emphasis: row.selected || row.activeFocus ? .85 : .32
                                        radius: 6
                                    }
                                    MouseArea {
                                        visible: !row.task
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: row.openDetails()
                                    }
                                    RowLayout {
                                        id: modelContents
                                        visible: !row.task
                                        anchors {left: parent.left; right: parent.right; top: parent.top; leftMargin: 17; rightMargin: 7; topMargin: 6}
                                        spacing: 7
                                        ModelUi.Badge {
                                            label: Format.badge(row.record.name,row.record.kind)
                                            tint: row.tint; diameter: 28
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true; spacing: 1
                                            VaultUi.Section {Layout.fillWidth: true; text: row.record.name || ""; wrapMode: Text.Wrap; font.pixelSize: 14}
                                            VaultUi.Hint {
                                                Layout.fillWidth: true; font.pixelSize: 11; wrapMode: Text.Wrap
                                                text: [vault.size(row.record.bytes) ? vault.size(row.record.bytes) + " on disk" : "",
                                                    row.current.length ? "Running" : !row.record.ready ? row.record.library_state || "Unavailable" :
                                                    row.fitState === "fits" ? "Ready to launch" : row.fitState === "conflict" ? "Needs space" : "Fit check needed",
                                                    page.engineName(row.current.length ? row.current[0].harness : row.record.engine)].filter(Boolean).join("  ·  ")
                                            }
                                        }
                                        VaultUi.Action {
                                            text: "Inspect"; glyph: "find"; implicitHeight: 26
                                            onClicked: page.inspect(row.record)
                                        }
                                        VaultUi.Action {
                                            text: vault.t("manage"); glyph: "settings"; implicitHeight: 26
                                            onClicked: row.openDetails()
                                        }
                                    }
                                }
                            }
                        }
                    }
                    ModelUi.Panel {
                        id: downloadsCard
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
                    id: modelInspector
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
                        VaultUi.Hint {
                            visible: !!page.current.library_reason
                            text: page.current.library_reason || ""
                            Layout.fillWidth: true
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
                                text: Format.openLabel(page.instance.harness); glyph: "external"
                                enabled: !vault.working
                                onClicked: page.openInstance(page.instance)
                            }
                            VaultUi.Action {
                                text: vault.t("optimize")
                                enabled: !!page.current.ready && !vault.working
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
                                text: "View launch recipes"
                                enabled: !!page.current.ready
                                onClicked: vault.previewModel(page.current.id, page.current.engine || "auto")
                            }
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
