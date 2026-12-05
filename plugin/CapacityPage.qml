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
    readonly property string pool: cap.pool === "shared" ? "Shared memory" : cap.pool === "host" ? "System RAM" :
                                   cap.pool === "gpu" ? "GPU memory" : "Memory"
    readonly property bool resolving: previewCard.showingConflict && previewCard.conflict && !dragging
    readonly property bool wide: availableWidth >= 1000
    property string inspected: ""
    onInspectedChanged: if (inspected) Qt.callLater(scrollInspection)
    function scrollToItem(item) {
        const view = page.contentItem
        if (!item || !view || typeof view.contentY !== "number") return
        const top = item.mapToItem(body, 0, 0).y
        const currentY = view.contentY - view.originY
        if (top < currentY || top + Math.min(item.height, view.height) > currentY + view.height)
            view.contentY = view.originY + Math.max(0, Math.min(top - 6, view.contentHeight - view.height))
    }
    function scrollInspection() {
        for (let i = 0; i < runningRows.count; i++) {
            const item = runningRows.itemAt(i)
            if (item && item.record.id === page.inspected) { page.scrollToItem(item); return }
        }
    }
    property bool dragging: false
    property string filter: ""
    property var runningIds: []
    function syncRunning() {
        const ids = vault.runningModels.map(r => r.id)
        if (JSON.stringify(ids) !== JSON.stringify(runningIds)) runningIds = ids
        if (inspected && !ids.includes(inspected)) inspected = ""
    }
    property var shelf: []
    property string shelfKey: ""

    function syncShelf() {
        if (dragging) return
        // Keep the drag source alive across telemetry samples.
        const list = vault.library.map(m => ({id: m.id, name: m.name, kind: m.kind,
                                             bytes: m.bytes, budget: m.budget_mib, engine: m.engine, ready: m.ready, libraryState: m.library_state}))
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
        const top = previewCard.mapToItem(body, 0, 0).y
        if (board.columns === 1 || top >= view.contentY + view.height - 45) page.scrollToItem(previewCard)
    }
    Connections {
        target: page.vault
        function onInventoryChanged() { page.syncShelf(); page.syncRunning() }
        function onPreviewIdChanged() {
            if (vault.previewId && !page.dragging) Qt.callLater(page.scrollPreview)
        }
    }
    Component.onCompleted: { syncShelf(); syncRunning() }
    onDraggingChanged: if (!dragging) syncShelf()

    ColumnLayout {
        id: body
        width: page.availableWidth
        spacing: Theme.compact ? 6 : 8
        LivePage {
            id: telemetry
            visible: !page.resolving && (showMemory || showSpeed)
            vault: page.vault
            inspected: page.inspected
            Layout.fillWidth: true
        }
        CapacityConflict {
            visible: page.resolving
            stateCard: previewCard
        }
        GridLayout {
            id: board
            visible:!page.resolving
            Layout.fillWidth: true
            columns: body.width >= 900 ? 3 : 1
            columnSpacing: 9; rowSpacing: 9
            CapacityCard {
                id: modelsCard
                Layout.fillWidth: true; Layout.preferredWidth: 27
                Layout.alignment:Qt.AlignTop
                title: "My models"; icon: "addons"


                VaultUi.Search {
                    id:filterBox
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
                    implicitHeight: Math.min(contentHeight, board.columns === 1 ? 208 : Math.max(268, page.height - telemetry.height - 114))
                    visible: count > 0
                    clip: true
                    spacing: 3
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
                        readonly property bool loaded:vault.runningModels.some(i=>i.model===modelData.id)
                        readonly property bool measured:typeof modelData.budget==="number"
                        readonly property bool shortOnSpace:measured && typeof page.cap.available_mib==="number" && modelData.budget>page.cap.available_mib
                        readonly property color outline: loaded || selected ? tint : Theme.muted
                        implicitHeight: rowContent.implicitHeight + 11
                        radius:8;color:"transparent"
                        Surface {anchors.fill:parent;radius:8;tint:modelRow.outline;emphasis:modelRow.selected || modelRow.activeFocus || mouse.containsMouse?1.0:0.82;neutral:!modelRow.loaded && !modelRow.selected}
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
                            id: rowContent
                            anchors {left:parent.left;right:parent.right;top:parent.top;leftMargin:7;rightMargin:7;topMargin:5}
                            spacing: 7
                            ModelUi.Badge {label:Format.badge(modelData.name,modelData.kind);tint:modelRow.tint;diameter:28}
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 1
                                VaultUi.Label {
                                    Layout.fillWidth: true; wrapMode: Text.Wrap
                                    text: modelData.name || modelData.id; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                                VaultUi.Hint {
                                    Layout.fillWidth: true; font.pixelSize: 11
                                    text: [modelRow.loaded ? "Running" : !modelData.ready ? modelData.libraryState || "Unavailable" : modelRow.shortOnSpace ? "Needs space" :
                                        modelRow.measured ? "Ready" : "Fit check", vault.size(modelData.bytes) ? vault.size(modelData.bytes) + " on disk" : ""].filter(Boolean).join("  ·  ")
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
            ColumnLayout {
                id: centerColumn
                Layout.fillWidth: true; Layout.preferredWidth: 44; Layout.alignment: Qt.AlignTop
                spacing: 9
                ColumnLayout {
                    id: recipeArea; Layout.fillWidth: true; spacing: 0
                    CapacityPreview {
                        id: previewCard
                        objectName: "capacityPreview"
                        vault: page.vault
                        Layout.fillWidth: true
                    }
                    CapacityCard {
                        id: emptyRecipe
                        visible: !vault.previewId
                        Layout.fillWidth: true; title: "Launch a model"; icon: "memory"
                        VaultUi.Hint { Layout.fillWidth: true; text: "Select a model to see its recipes and add a running instance." }
                    }
                }
                CapacityCard {
                    id: runningCard
                    Layout.fillWidth: true; title: "Running instances"; icon: "live"
                    subtitle: vault.runningModels.length ? String(vault.runningModels.length) : ""
                    VaultUi.Hint {visible: !vault.runningModels.length; text: "No active instances."; Layout.fillWidth: true}
                    Repeater {
                        id: runningRows
                        model: page.runningIds
                        ColumnLayout {
                            id: runItem
                            required property string modelData
                            readonly property var record: vault.runningModels.find(r => r.id === modelData) || {}
                            readonly property var usage: record.usage || {}
                            readonly property bool expanded: page.inspected === modelData
                            Layout.fillWidth: true; spacing: 2
                            CapacityRun {
                                vault: page.vault; entry: runItem.record; name: page.modelName(runItem.record.model)
                                kind: ((page.vault.inventory.models || []).find(m => m.id === runItem.record.model) || {}).kind || ""
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                VaultUi.Action {
                                    text: runItem.expanded ? "Close inspection" : "Inspect"; quiet: true; implicitHeight: 23
                                    onClicked: page.inspected = runItem.expanded ? "" : runItem.modelData
                                }
                                VaultUi.Hint {
                                    Layout.fillWidth: true; visible: Theme.prefs.widgets.includes("instances")
                                    text: [typeof runItem.usage.active_requests === "number" ? runItem.usage.active_requests + " active" : "",
                                        typeof runItem.usage.queued_requests === "number" ? runItem.usage.queued_requests + " queued" : ""].filter(Boolean).join("  ·  ")
                                }
                            }
                            VaultUi.Hint {
                                Layout.fillWidth: true; visible: runItem.expanded
                                text: ["Observed memory  " + vault.formatMemory(runItem.record.observed_mib),
                                    "Observed speed  " + (typeof runItem.usage.decode_tps === "number" ? Format.number(runItem.usage.decode_tps, "tok/s", 1) : "Unmeasured"),
                                    runItem.record.profile?.id].filter(Boolean).join("  ·  ")
                            }
                            VaultUi.Action {
                                visible: runItem.expanded; text: "Model details"; implicitHeight: 25
                                onClicked: vault.manage(runItem.record.model)
                            }
                        }
                    }
                }
                WorkspaceCards { id: workspaceCard; vault: page.vault; Layout.fillWidth: true }
                PaneOrder {
                    scope: "capacity.actions"; panes: [recipeArea,runningCard,workspaceCard]
                    titles: ["Launch recipe","Running instances","Workspaces"]
                }
            }
            CapacityCard {
                id: gaugeCard
                objectName: "capacityDropSurface"
                Layout.fillWidth: true; Layout.preferredWidth: 29; Layout.alignment: Qt.AlignTop
                title:page.cap.pool==="gpu"?"GPU capacity":page.pool+" capacity";icon:"memory"

                illuminated:true
                edge:vault.previewId && (vault.previewData || {}).state==="conflict"?Theme.red:Theme.cyan
                VaultUi.Section {
                    Layout.fillWidth:true;horizontalAlignment:Text.AlignHCenter
                    text: page.hardware.device_name || page.pool; font.pixelSize: 14; wrapMode: Text.Wrap
                }
                CapacityGauge {
                    id: diagram; vault: page.vault
                    Layout.fillWidth:true;showLegend:true
                    cylinderHeight: Math.max(232, Math.min(405, page.height - telemetry.height - 210))
                    preview: vault.previewId ? vault.previewData : null
                    onInspect: (modelId, instanceId) => {
                        if (instanceId) { page.inspected = instanceId; page.inspectInstance(instanceId); Qt.callLater(page.scrollInspection) }
                        else vault.manage(modelId)
                    }
                }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    text: typeof vault.memoryExplanation === "function" ? vault.memoryExplanation() : ""
                    visible: text.length > 0
                    font.pixelSize: 11
                }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    text: "Drag a model here to check its fit."
                    font.pixelSize: 11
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
            PaneOrder {
                scope: "capacity.columns"; panes: [modelsCard, centerColumn, gaugeCard]
                titles: ["Model shelf","Instances and recipes","Memory capacity"]
            }
        }
        CapacityCard {
            id: timelineCard
            visible: !page.resolving && Theme.prefs.widgets.includes("events")
            Layout.fillWidth: true
            title: "Event timeline"; icon: "live"
            subtitle: telemetry.heldSamples !== null ? "Paused" : "Last " + telemetry.windowSeconds / 60 + " min"
            VaultUi.Hint {
                visible: !telemetry.visibleEvents.length
                text: "No events in this window."
            }
            Flow {
                Layout.fillWidth: true
                spacing: 10
                Repeater {
                    model: telemetry.visibleEvents.slice(0, 5)
                    VaultUi.Hint {
                        required property var modelData
                        text: Qt.formatTime(new Date(modelData.time), "hh:mm:ss") + "   " + modelData.message
                        color: modelData.model ? vault.modelColor(modelData.model) : Theme.muted
                        width: Math.min(implicitWidth, Math.max(180, body.width * .32))
                    }
                }
            }
        }
        PaneOrder { scope: "capacity.sections"; panes: [telemetry,board,timelineCard]; titles: ["Live charts","Model workspace","Event timeline"] }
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
        width: Math.min(page.width - 8, 300, floatingLabel.implicitWidth + 28); height: floatingLabel.implicitHeight + 14
        radius: 6; color: Theme.raised; border.color: vault.modelColor(payloadId)
        VaultUi.Label {
            id: floatingLabel; anchors.centerIn: parent; width: parent.width - 12; wrapMode: Text.Wrap; horizontalAlignment:Text.AlignHCenter
            text: floating.caption; font.pixelSize: 12; font.weight: Font.DemiBold
        }
    }
}
