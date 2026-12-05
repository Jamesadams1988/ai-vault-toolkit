import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelFormat.js" as Format

VaultUi.Scroller {
    id: page
    required property var vault
    readonly property var cap: vault.inventory.capacity || {}
    readonly property var hw: vault.inventory.hardware || {}
    readonly property var rows: vault.runningModels
    readonly property bool wide: availableWidth >= 850
    property string inspected: ""
    readonly property var current: rows.find(r => r.id === inspected) || rows[0] || null
    property int windowSeconds: 60
    property var heldSamples: null
    property var heldEvents: []
    property double cursorTime: 0
    readonly property var timeline: heldSamples === null ? vault.history.samples : heldSamples
    readonly property double newest: timeline.length ? timeline[timeline.length - 1].time : 0
    readonly property double earliest: timeline.length ? timeline[0].time : 0
    readonly property double windowEnd: heldSamples === null ? newest : cursorTime
    readonly property var visibleSamples: timeline.filter(s => s.time <= windowEnd && s.time >= windowEnd - windowSeconds * 1000)
    readonly property var visibleEvents: (heldSamples === null ? vault.history.events : heldEvents).filter(e => e.time <= windowEnd && e.time >= windowEnd - windowSeconds * 1000)
    function pauseHistory() {
        if (heldSamples !== null || !timeline.length) return
        cursorTime = newest
        heldEvents = vault.history.events.slice()
        heldSamples = vault.history.samples.slice()
    }
    function definition(id) {
        return (vault.inventory.models || []).find(r => r.id === id) || {};
    }
    function name(id) {
        return definition(id).name || id;
    }
    function count(v) {
        return typeof v === "number" ? String(v) : "—";
    }
    function status(i) {
        return i.ready ? ((i.usage || {}).active_requests > 0 ? "Generating" : "Ready") : "Starting";
    }
    function series(field) {
        const lines = field === "observed" ? [
            {
                field: "budget",
                color: Theme.muted,
                label: "Model budgets",
                dashed: true
            },
            {
                field: "total",
                color: Theme.text,
                label: "Measured total"
            }
        ] : [];
        const seen = new Set();
        for (const sample of visibleSamples) {
            for (const key of Object.keys(sample.sources)) {
                if (seen.has(key) || typeof sample[field][key] !== "number")
                    continue;
                seen.add(key);
                const source = sample.sources[key];
                const duplicates = rows.filter(r => r.model === source.model).length > 1;
                lines.push({
                    id: key,
                    field: field,
                    color: vault.modelColor(source.model),
                    label: duplicates ? source.instance : name(source.model),
                    highlight: !!current && current.id === source.instance && current.model === source.model
                });
            }
        }
        return lines;
    }
    ColumnLayout {
        width: page.availableWidth
        spacing: 8
        Flow {
            Layout.fillWidth: true
            spacing: 5
            VaultUi.Heading { text: "Live"; font.pixelSize: 20; rightPadding: 12 }
            Repeater {
                model: [60, 300, 900, 1800]
                VaultUi.Action {
                    required property int modelData
                    text: modelData / 60 + " min"; selected: page.windowSeconds === modelData
                    onClicked: page.windowSeconds = modelData
                }
            }
            VaultUi.Action {
                text: page.heldSamples === null ? "Pause charts" : "Resume live"
                enabled: page.timeline.length > 0
                onClicked: { if (page.heldSamples === null) page.pauseHistory(); else page.heldSamples = null }
            }
        }
        RowLayout {
            visible: page.heldSamples !== null
            Layout.fillWidth: true
            VaultUi.Label { text: "Rewind" }
            Controls.Slider {
                Layout.fillWidth: true
                Accessible.name: "Chart history time"
                from: page.earliest; to: Math.max(from + 1, page.newest); value: page.cursorTime
                onMoved: page.cursorTime = value
            }
            VaultUi.Label { text: Qt.formatTime(new Date(page.windowEnd), "hh:mm:ss") }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            rowSpacing: 7
            columnSpacing: 8
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 800
                Layout.alignment: Qt.AlignTop
                spacing: 7
                VaultUi.Hint {
                    visible: !Theme.prefs.widgets.length
                    text: "Choose widgets in Settings to see live activity."
                }
                Repeater {
                    model: Theme.prefs.widgets
                    Loader {
                        required property string modelData
                        Layout.fillWidth: true
                        sourceComponent: ({
                                memory: memoryChart,
                                speed: speedChart,
                                instances: instanceCard,
                                events: eventCard
                            })[modelData] || null
                    }
                }
            }
            CapacityCard {
                Layout.fillWidth: true
                Layout.preferredWidth: page.wide ? 286 : 1
                Layout.maximumWidth: page.wide ? 320 : 9999
                Layout.alignment: Qt.AlignTop
                title: vault.poolTitle() + " capacity"
                VaultUi.Label { Layout.fillWidth: true; text: page.hw.device_name || "Device unreported"; wrapMode: Text.WrapAnywhere }
                CapacityGauge {
                    vault: page.vault; Layout.fillWidth: true; showLegend: true
                    cylinderHeight: page.wide ? 280 : 180
                    onInspect: (modelId, instanceId) => page.inspected = instanceId || (page.rows.find(r => r.model === modelId) || {}).id || ""
                }
            }
        }
    }
    Component {
        id: memoryChart
        HistoryChart {
            title: page.cap.pool === "gpu" ? "VRAM over time" : page.vault.poolTitle() + " memory over time"
            unit: "GB"
            memory: true
            stale: !!vault.statusError
            samples: page.visibleSamples
            windowSeconds: page.windowSeconds
            windowEnd: page.windowEnd
            paused: page.heldSamples !== null
            events: page.visibleEvents
            series: page.series("observed")
        }
    }
    Component {
        id: speedChart
        HistoryChart {
            title: "Decode speed"
            unit: "tok/s"
            stale: !!vault.statusError
            samples: page.visibleSamples
            windowSeconds: page.windowSeconds
            windowEnd: page.windowEnd
            paused: page.heldSamples !== null
            series: page.series("rates")
            emptyText: "Decode speed is unmeasured"
        }
    }
    Component {
        id: instanceCard
        GridLayout {
            id: inspectorLayout
            columns: width >= 650 ? 2 : 1
            columnSpacing: 7
            rowSpacing: 5
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 410
                Layout.alignment: Qt.AlignTop
                spacing: 5
                VaultUi.Hint {
                    visible: !page.rows.length
                    text: "No models are running."
                }
                Repeater {
                    model: page.rows
                    Controls.Button {
                        id: row
                        required property var modelData
                        readonly property color tint: vault.modelColor(modelData.model)
                        readonly property bool selected: !!page.current && modelData.id === page.current.id
                        readonly property var usage: modelData.usage || {}
                        Layout.fillWidth: true
                        implicitHeight: Math.max(38, contentItem.implicitHeight + 8)
                        text: page.name(modelData.model)
                        Accessible.name: "Inspect " + modelData.id
                        onClicked: page.inspected = modelData.id
                        background: Surface {
                            tint: row.tint
                            emphasis: row.selected ? .95 : .26
                            radius: 6
                        }
                        contentItem: RowLayout {
                            spacing: 6
                            ModelUi.Badge {
                                label: Format.badge(row.text, page.definition(row.modelData.model).kind)
                                tint: row.tint
                                diameter: 29
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                VaultUi.Label {
                                    text: row.text
                                    font.bold: true
                                    font.pixelSize: 14
                                    Layout.fillWidth: true
                                    wrapMode: Text.WrapAnywhere
                                }
                                VaultUi.Hint {
                                    text: row.modelData.id
                                    font.pixelSize: 10
                                    Layout.fillWidth: true
                                    wrapMode: Text.WrapAnywhere
                                }
                            }
                            ModelUi.Chip {
                                label: page.status(row.modelData)
                                tint: page.status(row.modelData) === "Ready" ? (Theme.light ? "#4b753b" : "#a1d467") : row.modelData.ready ? Theme.cyan : Theme.amber
                            }
                            VaultUi.Hint {
                                visible: row.width >= 355
                                text: page.count(row.usage.active_requests) + " active"
                                font.pixelSize: 11
                            }
                            VaultUi.Hint {
                                visible: row.width >= 425
                                text: page.count(row.usage.queued_requests) + " queued"
                                font.pixelSize: 11
                            }
                        }
                    }
                }
            }
            Item {
                id: detail
                visible: !!page.current
                Layout.fillWidth: true
                Layout.preferredWidth: 300
                Layout.alignment: Qt.AlignTop
                implicitHeight: details.implicitHeight + 18
                readonly property var record: page.current || {}
                readonly property var band: (page.cap.bands || []).find(b => b.instance === record.id)
                readonly property color tint: vault.modelColor(record.model)
                Surface {
                    anchors.fill: parent
                    tint: detail.tint
                    emphasis: .72
                    radius: 6
                }
                ColumnLayout {
                    id: details
                    anchors {
                        left: parent.left
                        right: parent.right
                        top: parent.top
                        margins: 9
                    }
                    spacing: 5
                    RowLayout {
                        Layout.fillWidth: true
                        ModelUi.Badge {
                            label: Format.badge(page.name(detail.record.model), page.definition(detail.record.model).kind)
                            tint: detail.tint
                            diameter: 35
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            VaultUi.Label {
                                text: page.name(detail.record.model) || ""
                                font.pixelSize: 16
                                font.bold: true
                                Layout.fillWidth: true
                                wrapMode: Text.WrapAnywhere
                            }
                            VaultUi.Hint {
                                text: detail.record.id || ""
                                font.pixelSize: 11
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 3
                        Repeater {
                            model: [["budget", vault.formatMemory(detail.band ? detail.band.mib : null)], ["observed", vault.formatMemory(detail.record.observed_mib)], ["context", typeof detail.record.context === "number" ? detail.record.context.toLocaleString(Qt.locale(), "f", 0) : "—"], ["runtime", detail.record.harness === "llama" ? "llama.cpp" : detail.record.harness || "—"]]
                            Item {
                                id: fact
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                implicitHeight: 35
                                Surface {
                                    anchors.fill: parent
                                    neutral: true
                                    radius: 4
                                }
                                Column {
                                    width: parent.width
                                    anchors.verticalCenter: parent.verticalCenter
                                    VaultUi.Label {
                                        width: parent.width
                                        text: fact.modelData[1]
                                        font.pixelSize: 11
                                        font.bold: true
                                        horizontalAlignment: Text.AlignHCenter
                                        maximumLineCount: 1
                                        elide: Text.ElideRight
                                    }
                                    VaultUi.Hint {
                                        width: parent.width
                                        text: fact.modelData[0]
                                        font.pixelSize: 10
                                        horizontalAlignment: Text.AlignHCenter
                                    }
                                }
                            }
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 4
                        VaultUi.Action {
                            text: Format.openLabel(detail.record.harness)
                            visible: !!page.current && !!page.current.harness && page.current.ready
                            primary: true
                            enabled: !vault.working
                            onClicked: vault.act(["open", page.current.harness, "--instance", page.current.id], "Opening app…")
                        }
                        VaultUi.Action {
                            text: "Inspect"
                            onClicked: vault.manage(page.current.model)
                        }
                        VaultUi.Action {
                            text: "Unload"
                            enabled: !vault.working
                            onClicked: vault.act(["stop", "--instance", page.current.id], "Unloading instance…")
                        }
                    }
                }
            }
        }
    }
    Component {
        id: eventCard
        Item {
            implicitHeight: timeline.implicitHeight + 20
            Surface {
                anchors.fill: parent
                neutral: true
                radius: 8
            }
            ColumnLayout {
                id: timeline
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 10
                }
                spacing: 5
                RowLayout {
                    Layout.fillWidth: true
                    VaultUi.Section {
                        text: "Event timeline"
                        Layout.fillWidth: true
                        font.pixelSize: 16
                    }
                    VaultUi.Hint {
                        text: page.windowSeconds / 60 + " min"
                        font.pixelSize: 11
                    }
                }
                VaultUi.Hint {
                    visible: !vault.history.events.length
                    text: "Waiting for the first sample."
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: page.visibleEvents.slice(0, Math.max(1, Math.min(5, Math.floor(timeline.width / 125)))).reverse()
                        RowLayout {
                            required property var modelData
                            width: Math.min(timeline.width, Math.max(110, Math.floor(timeline.width / Math.max(1, Math.min(5, Math.floor(timeline.width / 125)))) - 10))
                            spacing: 6
                            Rectangle {
                                width: 7
                                height: 7
                                radius: 4
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 3
                                color: modelData.model ? vault.modelColor(modelData.model) : Theme.amber
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                VaultUi.Hint {
                                    text: Qt.formatTime(new Date(modelData.time), "hh:mm:ss")
                                    font.pixelSize: 11
                                    color: Theme.text
                                }
                                VaultUi.Hint {
                                    text: modelData.message
                                    Layout.fillWidth: true
                                    font.pixelSize: 11
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
