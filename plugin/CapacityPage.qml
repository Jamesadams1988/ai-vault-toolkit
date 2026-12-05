import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelFormat.js" as Format

VaultUi.Scroller {
    id: page
    required property var vault
    signal inspectInstance(string instanceId)
    readonly property var cap: vault.inventory.capacity || ({})
    readonly property var hardware: vault.inventory.hardware || ({})
    readonly property var saved: vault.inventory.workspaces || []
    readonly property string pool: cap.pool === "shared" ? "Shared memory" : cap.pool === "host" ? "System RAM" :
                                   cap.pool === "gpu" ? "GPU memory" : "Memory"
    property bool dragging: false
    property string pendingDelete: ""
    property string filter: ""
    property var shelf: []
    property string shelfKey: ""

    function syncShelf() {
        if (dragging) return
        // Keep the drag source alive across telemetry samples.
        const list = vault.library.map(m => ({id: m.id, name: m.name, kind: m.kind,
                                             bytes: m.bytes, budget: m.budget_mib, engine: m.engine}))
        const key = JSON.stringify(list)
        if (key !== shelfKey) { shelfKey = key; shelf = list }
    }
    function modelName(id) {
        const row = (vault.inventory.models || []).find(m => m.id === id)
        return row ? row.name || id : id
    }
    function preview(id, engine) {
        vault.previewModel(id, engine || "auto")
    }
    function scrollPreview() {
        const view = page.contentItem
        if (!previewCard.visible || !view || typeof view.contentY !== "number") return
        view.contentY = view.originY + Math.max(0, Math.min(previewCard.y - 8, view.contentHeight - view.height))
    }
    Connections {
        target: page.vault
        function onInventoryChanged() { page.syncShelf() }
        function onPreviewIdChanged() {
            if (vault.previewId && !page.dragging) Qt.callLater(page.scrollPreview)
        }
    }
    Component.onCompleted: syncShelf()
    onDraggingChanged: if (!dragging) syncShelf()

    ColumnLayout {
        id: body
        width: page.availableWidth
        spacing: Theme.compact ? 8 : 12
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                spacing: 2; Layout.fillWidth: true
                VaultUi.Heading { text: "Model capacity"; font.pixelSize: Theme.compact ? 22 : 26 }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    text: [page.hardware.device_name, page.pool].filter(Boolean).join("   /   ")
                }
            }
            VaultUi.Action { text: "Find models"; onClicked: vault.go("find") }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: body.width > 615 ? 4 : 2
            columnSpacing: 7; rowSpacing: 5
            Repeater {
                model: [
                    {label: "Total capacity", value: page.cap.total_mib, icon:"memory", tint: Theme.amber},
                    {label: "Model budgets", value: page.cap.budget_mib, icon:"capacity", tint: Theme.violet},
                    {label: "Protected headroom", value: page.cap.reserve_mib, icon:"protected", tint: Theme.muted},
                    {label: "Available to load", value: page.cap.available_mib, icon:"memory", tint: Theme.cyan}
                ]
                Rectangle {
                    required property var modelData
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    implicitHeight: Theme.compact ? 48 : 58; radius: 7
                    color: Qt.tint(Theme.panel, Qt.alpha(modelData.tint, 0.045))
                    border.color: Qt.alpha(modelData.tint, 0.29 + Theme.glow*0.36)
                    NavGlyph {x:12; anchors.verticalCenter:parent.verticalCenter; implicitWidth:23; implicitHeight:23; symbol:modelData.icon; ink:modelData.tint}
                    Column {
                        x: 44; anchors.verticalCenter: parent.verticalCenter; spacing: 1
                        VaultUi.Label { text: vault.gib(modelData.value); font.pixelSize: 17; font.weight: Font.DemiBold; color: modelData.tint }
                        VaultUi.Hint { text: modelData.label; font.pixelSize: 11 }
                    }
                }
            }
        }
        CapacityPreview {
            id: previewCard
            objectName: "capacityPreview"
            vault: page.vault
            Layout.fillWidth: true
            visible: !!vault.previewId && !page.dragging
        }
        GridLayout {
            id: board
            Layout.fillWidth: true
            columns: body.width >= 895 ? 3 : body.width >= 615 ? 2 : 1
            columnSpacing: 9; rowSpacing: 9
            CapacityCard {
                id: modelsCard
                Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                title: "My models"; icon: "library"
                VaultUi.Search {
                    Layout.fillWidth: true
                    placeholderText: "Filter downloaded models"; Accessible.name: placeholderText
                    onTextEdited: page.filter = text
                }
                VaultUi.Hint {
                    visible: !page.shelf.length; Layout.fillWidth: true
                    text: vault.loadingStatus ? "Reading local models…" : "Download a model to preview its memory budget."
                }
                VaultUi.Action { visible: !page.shelf.length && !vault.loadingStatus; text: "Browse models"; onClicked: vault.go("find") }
                VaultUi.Hint {
                    visible: page.shelf.length > 0 && localRows.count === 0; text: "No matching local models."
                }
                ListView {
                    id: localRows
                    Layout.fillWidth: true
                    implicitHeight: Math.min(contentHeight, Theme.compact ? 265 : 335)
                    visible: count > 0
                    clip: true
                    spacing: 5
                    reuseItems: false
                    boundsBehavior: Flickable.StopAtBounds
                    Controls.ScrollBar.vertical: Controls.ScrollBar { policy: localRows.contentHeight > localRows.height ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff }
                    model: page.shelf.filter(m => !page.filter || (m.name || m.id).toLowerCase().includes(page.filter.toLowerCase()))
                    delegate: Rectangle {
                        id: modelRow
                        objectName: "capacityModel-" + modelData.id
                        required property var modelData
                        readonly property color tint: vault.modelColor(modelData.id)
                        readonly property bool selected: vault.previewId === modelData.id
                        width: localRows.width - (localRows.contentHeight > localRows.height ? 8 : 0)
                        implicitHeight: Theme.compact ? 52 : 61
                        radius: 6
                        border.width: selected || activeFocus ? 2 : 1
                        border.color: Qt.alpha(tint, selected || activeFocus ? 1 : 0.34 + Theme.glow*0.24)
                        color: Qt.tint(Theme.raised, Qt.alpha(tint, mouse.containsMouse || selected ? 0.14 : 0.045))
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: "Preview " + (modelData.name || modelData.id)
                        Accessible.onPressAction: choose()
                        Keys.onReturnPressed: choose()
                        Keys.onSpacePressed: choose()
                        function choose() {
                            page.preview(modelData.id, modelData.engine)
                            Qt.callLater(page.scrollPreview)
                        }
                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 9 }
                            spacing: 7
                            VaultUi.Hint { text: "⠿"; color: Theme.muted; font.pixelSize: 14 }
                            ModelUi.Badge { label:Format.badge(modelData.name,modelData.kind);tint:modelRow.tint;diameter:30 }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                VaultUi.Label {
                                    Layout.fillWidth: true; maximumLineCount: 1; elide: Text.ElideRight
                                    text: modelData.name || modelData.id; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                                VaultUi.Hint {
                                    Layout.fillWidth: true; maximumLineCount: 1; elide: Text.ElideRight; font.pixelSize: 11
                                    text: [vault.size(modelData.bytes) ? vault.size(modelData.bytes) + " on disk" : "Disk size unavailable",
                                           typeof modelData.budget === "number" ? vault.gib(modelData.budget) + " budget" : "Fit check needed"].join("  ·  ")
                                }
                            }
                        }
                        MouseArea {
                            id: mouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            preventStealing: true
                            drag.target: floating
                            drag.threshold: 5
                            onPressed: event => {
                                modelRow.forceActiveFocus()
                                const p = modelRow.mapToItem(page, event.x, event.y)
                                floating.x = p.x - 14; floating.y = p.y - 14
                                floating.payloadId = modelData.id; floating.payloadEngine = modelData.engine || "auto"
                                floating.caption = modelData.name || modelData.id
                            }
                            drag.onActiveChanged: {
                                page.dragging = drag.active
                                if (drag.active) floating.Drag.active = true
                            }
                            onReleased: {
                                if (floating.Drag.active) {
                                    floating.Drag.drop()
                                    floating.Drag.active = false
                                } else modelRow.choose()
                            }
                            onCanceled: { floating.Drag.cancel(); floating.Drag.active = false; page.dragging = false }
                        }
                    }
                }
            }
            CapacityCard {
                id: gaugeCard
                objectName: "capacityDropSurface"
                Layout.fillWidth: true; Layout.preferredWidth: 1.08; Layout.alignment: Qt.AlignTop
                title: page.pool + " capacity"; icon: "capacity"
                edge: vault.previewId && (vault.previewData || {}).state === "conflict" ? Theme.red :
                    Qt.alpha(Theme.cyan, drop.containsDrag ? 0.96 : 0.31 + Theme.glow*0.2)
                VaultUi.Label {
                    Layout.fillWidth: true; color: Theme.cyan; font.weight: Font.DemiBold; font.pixelSize: 18
                    text: typeof page.cap.available_mib === "number" ? vault.gib(page.cap.available_mib) + " available now" : "Available memory unknown"
                }
                CapacityGauge {
                    id: diagram; vault: page.vault
                    Layout.fillWidth: true
                    preview: vault.previewId ? vault.previewData : null
                    onInspect: (modelId, instanceId) => {
                        if (instanceId) page.inspectInstance(instanceId)
                        else vault.manage(modelId)
                    }
                }
                VaultUi.Hint {
                    text: vault.previewId && (vault.previewData || {}).state === "fits" ?
                          vault.gib(vault.previewData.remaining_mib) + " available after loading" :
                          vault.previewId && (vault.previewData || {}).state === "conflict" ?
                          "Load preview exceeds available memory" : "Drop a model here to preview its fit."
                    Layout.fillWidth: true
                    color: vault.previewId && (vault.previewData || {}).state === "conflict" ? Theme.red : Theme.muted
                }
                // This covers the whole card while preserving the pointer targets of its visible legend.
                DropArea {
                    id: drop
                    parent: gaugeCard; anchors.fill: parent
                    keys: ["ai-vault-model"]
                    onEntered: e => {
                        if (e.source && e.source.payloadId) page.preview(e.source.payloadId, e.source.payloadEngine)
                    }
                    onDropped: e => {
                        if (!e.source || !e.source.payloadId) return
                        if (vault.previewId !== e.source.payloadId) page.preview(e.source.payloadId, e.source.payloadEngine)
                        e.acceptProposedAction()
                        Qt.callLater(page.scrollPreview)
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.preferredWidth: 1.12; Layout.alignment: Qt.AlignTop
                Layout.columnSpan: board.columns === 2 ? 2 : 1
                spacing: 9
                CapacityCard {
                    Layout.fillWidth: true
                    title: "Running instances"; icon: "live"
                    VaultUi.Hint {
                        visible: !vault.runningModels.length
                        text: "No active instances."
                        Layout.fillWidth: true
                    }
                    Repeater {
                        model: vault.runningModels
                        ColumnLayout {
                            required property var modelData
                            readonly property var entry: modelData
                            readonly property var band: (page.cap.bands || []).find(b => b.instance === entry.id)
                            Layout.fillWidth: true; spacing: 4
                            VaultUi.Label {
                                Layout.fillWidth: true; font.weight: Font.DemiBold; font.pixelSize: 13
                                color: vault.modelColor(entry.model); text: page.modelName(entry.model)
                            }
                            VaultUi.Hint {
                                Layout.fillWidth: true
                                text: [entry.id, entry.ready ? "Ready" : "Starting", band ? vault.gib(band.mib) + " budget" : "Budget unmeasured"].join("  ·  ")
                            }
                            Flow {
                                Layout.fillWidth: true; spacing: 4
                                VaultUi.Action { visible: entry.ready && !!entry.harness; text: "Open app"; enabled: !vault.working; onClicked: vault.act(["open", entry.harness, "--instance", entry.id], "Opening instance…") }
                                VaultUi.Action { text: "Unload"; enabled: !vault.working; onClicked: vault.act(["stop","--instance",entry.id], "Unloading " + entry.id + "…") }
                            }
                        }
                    }
                }
                CapacityCard {
                    Layout.fillWidth: true; title: "Saved workspaces"; icon: "addons"
                    VaultUi.Hint {
                        visible: !page.saved.length
                        text: "Save the current set of running models to load together later."
                        Layout.fillWidth: true
                    }
                    VaultUi.Search {
                        id: workspaceName; Layout.fillWidth: true
                        placeholderText: "Workspace name"; Accessible.name: placeholderText
                        maximumLength: 64
                        onAccepted: if (saveButton.enabled) saveButton.clicked()
                    }
                    VaultUi.Action {
                        id: saveButton
                        text: page.saved.some(group => group.name === workspaceName.text.trim()) ? "Update workspace" : "Save workspace"
                        enabled: !!workspaceName.text.trim() && vault.runningModels.length > 0 && !vault.working
                        onClicked: vault.act(["workspace", "save", "--", workspaceName.text.trim()], "Saving workspace…")
                    }
                    Repeater {
                        model: page.saved
                        ColumnLayout {
                            required property var modelData
                            readonly property var group: modelData
                            Layout.fillWidth: true; spacing: 3
                            VaultUi.Section { text: group.name; Layout.fillWidth: true }
                            VaultUi.Hint {
                                Layout.fillWidth: true
                                text: (group.instances || []).map(i => page.modelName(i.model)).join("  ·  ")
                            }
                            Flow {
                                Layout.fillWidth: true; spacing: 4
                                VaultUi.Action {
                                    text: "Restore"; enabled: !vault.working
                                    onClicked: vault.act(["workspace","restore","--",group.name], "Restoring workspace…")
                                }
                                VaultUi.Action {
                                    text: page.pendingDelete === group.name ? "Confirm removal" : "Remove"
                                    quiet: true; enabled: !vault.working
                                    onClicked: {
                                        if (page.pendingDelete === group.name) {
                                            vault.act(["workspace","delete","--",group.name], "Removing workspace…")
                                            page.pendingDelete = ""
                                        } else page.pendingDelete = group.name
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        CapacityCard {
            Layout.fillWidth: true
            title: "Recent activity"; icon: "live"
            visible: !!vault.history && vault.history.events.length > 0
            GridLayout {
                Layout.fillWidth: true
                columns: body.width >= 760 ? 3 : 1
                columnSpacing: 18; rowSpacing: 5
                Repeater {
                    model: vault.history ? vault.history.events.slice(0, 3) : []
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 7
                        Rectangle {
                            implicitWidth: 6; implicitHeight: 6; radius: 3
                            color: modelData.model ? vault.modelColor(modelData.model) : Theme.cyan
                        }
                        VaultUi.Hint {
                            Layout.fillWidth: true; maximumLineCount: 2; elide: Text.ElideRight
                            text: Qt.formatTime(new Date(modelData.time), "hh:mm") + "   " + modelData.message
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        // ScrollView reparents unqualified visual children into its scrolling content. The drag proxy
        // instead follows the pointer in the stable viewport, above both source and destination.
        id: floating
        parent: page
        property string payloadId: ""
        property string payloadEngine: "auto"
        property string caption: ""
        Drag.source: floating
        Drag.keys: ["ai-vault-model"]
        Drag.hotSpot.x: 14; Drag.hotSpot.y: 14
        visible: Drag.active
        z: 5
        width: Math.min(215, floatingLabel.implicitWidth + 28); height: 32
        radius: 6; color: Theme.raised; border.color: vault.modelColor(payloadId)
        VaultUi.Label {
            id: floatingLabel; anchors.centerIn: parent
            text: floating.caption; font.pixelSize: 12; font.weight: Font.DemiBold
        }
    }
}
