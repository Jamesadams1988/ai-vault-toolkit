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
    readonly property bool resolving:!!vault.previewId && !dragging && (vault.previewData || {}).state==="conflict"
    readonly property bool wide: availableWidth >= 1000
    readonly property int diagramHeight: Math.max(218,Math.min(329, height - (Theme.compact ? 225 : 255)))
    property bool searching: false
    property bool editingWorkspace: false
    readonly property var matchingWorkspace: saved.find(workspace => {
        const rows = workspace.instances || []
        return rows.length > 0 && rows.length === vault.runningModels.length && rows.every(r =>
            vault.runningModels.some(i => i.model === r.model && i.id === r.id && (!r.profile || typeof r.profile !== "string" || (i.profile || {}).id === r.profile)))
    }) || null
    readonly property bool showEditor: editingWorkspace || !saved.length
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
        GridLayout {
            Layout.fillWidth:true
            visible:!page.resolving
            columns: page.wide ? 5 : body.width >= 640 ? 4 : 2
            rowSpacing:6; columnSpacing:8
            ColumnLayout {
                Layout.fillWidth:true; Layout.preferredWidth:page.wide?307:1
                Layout.columnSpan:page.wide?1:parent.columns; spacing:2
                VaultUi.Heading {
                    text:"Your models, in balance.";font.pixelSize:page.wide && page.width<1130?23:27
                    font.weight:Font.Bold;Layout.fillWidth:true
                }
                VaultUi.Hint {text:"Load models and see how much memory remains."; font.pixelSize:13;Layout.fillWidth:true}
            }
            Repeater {
                model:[
                    {label:"total",value:page.cap.total_mib,icon:"memory",tint:Theme.amber,detail:page.hardware.device_name || page.pool},
                    {label:"model budgets",value:page.cap.budget_mib,icon:"capacity",tint:Theme.violet,detail:vault.runningModels.length+" running instances"},
                    {label:"protected",value:page.cap.reserve_mib,icon:"protected",tint:Theme.muted,detail:"Reserved headroom"},
                    {label:"available",value:page.cap.available_mib,icon:"memory",tint:Theme.cyan,detail:"For another model"}
                ]
                CapacityMetric {
                    required property var modelData
                    value:vault.formatMemory(modelData.value);label:modelData.label;detail:modelData.detail
                    symbol:modelData.icon;tint:modelData.tint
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
            visible:!page.resolving
            Layout.fillWidth: true
            columns: body.width >= 895 ? 3 : body.width >= 615 ? 2 : 1
            columnSpacing: 9; rowSpacing: 9
            CapacityCard {
                id: modelsCard
                Layout.fillWidth: true; Layout.preferredWidth: 0.96
                Layout.fillHeight:board.columns===3;Layout.alignment:Qt.AlignTop
                title: "My models"; icon: "addons"
                headerAction:"Filter downloaded models";headerSymbol:"find"
                onHeaderClicked:{page.searching=!page.searching;if(page.searching)filterBox.forceActiveFocus();else {page.filter="";filterBox.text=""}}

                VaultUi.Search {
                    id:filterBox; visible:page.searching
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
                    implicitHeight: Math.min(contentHeight, Theme.compact ? 295 : 362)
                    visible: count > 0
                    clip: true
                    spacing: 8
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
                        implicitHeight: Theme.compact ? 63 : 77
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
                            anchors { fill: parent; leftMargin: 9; rightMargin: 9 }
                            spacing: 8
                            VaultUi.Hint { text: "⠿"; color: Theme.muted; font.pixelSize: 14 }
                            ModelUi.Badge { label:Format.badge(modelData.name,modelData.kind);tint:modelRow.tint;diameter:Theme.compact?34:42 }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                VaultUi.Label {
                                    Layout.fillWidth: true; maximumLineCount: 1; elide: Text.ElideRight
                                    text:modelData.name || modelData.id;font.pixelSize:Theme.compact?15:17;font.weight:Font.Bold
                                }
                                VaultUi.Hint {
                                    Layout.fillWidth:true; maximumLineCount:1; elide:Text.ElideRight; font.pixelSize:11
                                    text:"Disk: "+(vault.size(modelData.bytes) || "—")+"   |   Runtime: "+(modelRow.measured?vault.formatMemory(modelData.budget):"—")
                                }
                            }
                            ModelUi.Chip {
                                visible:modelRow.width>=285
                                label:modelRow.loaded?"Loaded":!modelRow.measured?"Fit check":modelRow.shortOnSpace?"Needs space":"Fits"
                                tint:modelRow.loaded?"#99d879":!modelRow.measured?Theme.amber:modelRow.shortOnSpace?Theme.red:Theme.cyan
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
                Layout.fillWidth: true; Layout.preferredWidth: 1.02; Layout.alignment: Qt.AlignTop
                title:page.cap.pool==="gpu"?"GPU capacity":page.pool+" capacity";icon:"memory"
                subtitle:[page.hardware.device_name,vault.formatMemory(page.cap.total_mib)].filter(Boolean).join("  ·  ")
                illuminated:true
                edge:vault.previewId && (vault.previewData || {}).state==="conflict"?Theme.red:Theme.cyan
                VaultUi.Section {
                    Layout.fillWidth:true;horizontalAlignment:Text.AlignHCenter
                    text:"Memory budgets";font.pixelSize:16
                }
                CapacityGauge {
                    id: diagram; vault: page.vault
                    Layout.fillWidth:true;callouts:true;showLegend:bar || width<294
                    cylinderHeight:page.diagramHeight
                    preview: vault.previewId ? vault.previewData : null
                    onInspect: (modelId, instanceId) => {
                        if (instanceId) page.inspectInstance(instanceId)
                        else vault.manage(modelId)
                    }
                }
                VaultUi.Hint {
                    text: vault.previewId && (vault.previewData || {}).state === "fits" ?
                          vault.formatMemory(vault.previewData.remaining_mib) + " available after loading" :
                          vault.previewId && (vault.previewData || {}).state === "conflict" ?
                          "Load preview exceeds available memory" : "✥   Drag a model anywhere onto the capacity display"
                    Layout.fillWidth: true;font.italic:!vault.previewId;font.pixelSize:12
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
                Layout.fillWidth: true; Layout.preferredWidth: 1.18; Layout.alignment: Qt.AlignTop
                Layout.columnSpan: board.columns === 2 ? 2 : 1
                spacing: 9
                CapacityCard {
                    Layout.fillWidth:true
                    VaultUi.Action {
                        Layout.alignment:Qt.AlignRight;visible:!vault.previewId
                        text:"Load model";selected:true;Layout.preferredWidth:150;implicitHeight:35
                        onClicked:{
                            if(!page.shelf.length){vault.go("find");return}
                            page.searching=true;filterBox.forceActiveFocus()
                            page.contentItem.contentY=page.contentItem.originY+Math.max(0,modelsCard.y-6)
                        }
                    }
                    RowLayout {
                        Layout.fillWidth:true;spacing:8
                        NavGlyph {symbol:"capacity";ink:Theme.text;implicitWidth:21;implicitHeight:21}
                        VaultUi.Section {text:"Running instances";font.pixelSize:Theme.compact?15:17;font.weight:Font.Bold;Layout.fillWidth:true}
                    }
                    Rectangle {Layout.fillWidth:true;implicitHeight:1;color:Qt.alpha(Theme.muted,0.32)}
                    VaultUi.Hint {visible:!vault.runningModels.length;text:"No active instances.";Layout.fillWidth:true}
                    Repeater {
                        model:vault.runningModels
                        CapacityRun {
                            required property var modelData
                            vault:page.vault;entry:modelData;name:page.modelName(modelData.model)
                            kind:((page.vault.inventory.models || []).find(m=>m.id===modelData.model) || {}).kind || ""
                        }
                    }
                }
                CapacityCard {
                    Layout.fillWidth:true; title:page.matchingWorkspace?"Current workspace":"Saved workspaces";icon:"addons"
                    RowLayout {
                        visible:!!page.saved.length && !page.showEditor;Layout.fillWidth:true;spacing:9
                        Rectangle {implicitWidth:3;Layout.fillHeight:true;color:Theme.violet;radius:2}
                        ColumnLayout {
                            Layout.fillWidth:true;spacing:4
                            readonly property var group:page.matchingWorkspace || page.saved[0] || {}
                            VaultUi.Label {text:parent.group.name || "";font.bold:true;font.pixelSize:19;Layout.fillWidth:true}
                            VaultUi.Hint {text:(parent.group.instances || []).map(r=>page.modelName(r.model)).join(" + ");Layout.fillWidth:true;maximumLineCount:2;elide:Text.ElideRight}
                        }
                        ColumnLayout {
                            VaultUi.Action {text:"Save workspace";selected:true;onClicked:{page.editingWorkspace=true;workspaceName.forceActiveFocus()}}
                            VaultUi.Action {text:"Manage";onClicked:page.editingWorkspace=true}
                        }
                    }
                    RowLayout {
                        visible:page.showEditor; Layout.fillWidth:true
                        VaultUi.Search {
                            id:workspaceName;Layout.fillWidth:true;Layout.minimumWidth:0
                            placeholderText:"Workspace name";Accessible.name:placeholderText;maximumLength:64
                            onAccepted:if(saveButton.enabled) saveButton.clicked()
                        }
                        VaultUi.Action {
                            id:saveButton
                            text:page.saved.some(group=>group.name===workspaceName.text.trim())?"Update workspace":"Save workspace"
                            enabled:!!workspaceName.text.trim() && vault.runningModels.length>0 && !vault.working
                            onClicked:{page.editingWorkspace=true;vault.act(["workspace","save","--",workspaceName.text.trim()],"Saving workspace…")}
                        }
                    }
                    Repeater {
                        model:page.showEditor?page.saved:[]
                        ColumnLayout {
                            required property var modelData
                            readonly property var group:modelData
                            Layout.fillWidth:true;spacing:4
                            VaultUi.Section {text:group.name;Layout.fillWidth:true}
                            VaultUi.Hint {text:(group.instances || []).map(r=>page.modelName(r.model)).join(" + ");Layout.fillWidth:true}
                            Flow {
                                Layout.fillWidth:true;spacing:5
                                VaultUi.Action {text:"Restore";enabled:!vault.working;onClicked:vault.act(["workspace","restore","--",group.name],"Restoring workspace…")}
                                VaultUi.Action {
                                    text:page.pendingDelete===group.name?"Confirm removal":"Remove";enabled:!vault.working
                                    onClicked:{if(page.pendingDelete===group.name){vault.act(["workspace","delete","--",group.name],"Removing workspace…");page.pendingDelete=""}else page.pendingDelete=group.name}
                                }
                                VaultUi.Action {text:"Done";quiet:true;onClicked:page.editingWorkspace=false}
                            }
                        }
                    }
                }
            }
        }
        CapacityCard {
            id:activityCard
            Layout.fillWidth:true
            readonly property var activeRows:vault.runningModels.filter(i=>(i.usage || {}).active_requests>0).slice(0,2)
            readonly property var events:vault.history ? vault.history.events : []
            visible:!page.resolving && (activeRows.length>0 || events.length>0)
            GridLayout {
                id:activityGrid
                Layout.fillWidth:true
                columns:body.width>=680?3:1
                columnSpacing:16;rowSpacing:6
                RowLayout {
                    NavGlyph {symbol:"live";ink:Theme.amber;implicitWidth:23;implicitHeight:23}
                    VaultUi.Section {text:"Recent activity";font.pixelSize:17;font.weight:Font.Bold}
                }
                Repeater {
                    model:activityCard.activeRows || []
                    Item {
                        required property var modelData
                        Layout.fillWidth:true;Layout.preferredWidth:1;implicitHeight:51
                        Surface {anchors.fill:parent;neutral:true;radius:7}
                        RowLayout {
                            anchors.fill:parent;anchors.margins:9;spacing:9
                            Rectangle {implicitWidth:8;implicitHeight:8;radius:4;color:Theme.cyan}
                            NavGlyph {symbol:"live";ink:Theme.text;implicitWidth:20;implicitHeight:20}
                            ColumnLayout {
                                Layout.fillWidth:true;spacing:1
                                VaultUi.Section {text:page.modelName(modelData.model);font.pixelSize:14;Layout.fillWidth:true;maximumLineCount:1;elide:Text.ElideRight}
                                VaultUi.Hint {text:modelData.id+" · Generating";font.pixelSize:11;Layout.fillWidth:true;maximumLineCount:1;elide:Text.ElideRight}
                            }
                            VaultUi.Section {text:typeof modelData.usage.decode_tps==="number" ? Number(modelData.usage.decode_tps.toFixed(1))+" tok/s" : modelData.usage.active_requests+" active";color:vault.modelColor(modelData.model)}
                        }
                    }
                }
                Repeater {
                    model:activityCard.activeRows.length ? [] : activityCard.events.slice(0,2)
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth:true
                        Rectangle {implicitWidth:7;implicitHeight:7;radius:4;color:modelData.model?vault.modelColor(modelData.model):Theme.cyan}
                        VaultUi.Hint {Layout.fillWidth:true; maximumLineCount:2;elide:Text.ElideRight;text:Qt.formatTime(new Date(modelData.time),"hh:mm")+"   "+modelData.message}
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
