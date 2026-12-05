import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: page
    required property var vault
    readonly property var cap: vault.inventory.capacity || {}
    readonly property var hw: vault.inventory.hardware || {}
    readonly property var rows: vault.runningModels
    readonly property bool wide: width >= 820
    property string inspected: ""
    readonly property var current: rows.find(r => r.id === inspected) || null
    property int windowSeconds: 60
    property var heldSamples: null
    property var heldEvents: []
    property double cursorTime: 0
    readonly property var timeline: heldSamples === null ? (vault.history?.samples || []) : heldSamples
    readonly property double newest: timeline.length ? timeline[timeline.length - 1].time : 0
    readonly property double earliest: timeline.length ? timeline[0].time : 0
    readonly property double windowEnd: heldSamples === null ? newest : cursorTime
    readonly property var visibleSamples: timeline.filter(s => s.time <= windowEnd && s.time >= windowEnd - windowSeconds * 1000)
    readonly property var visibleEvents: (heldSamples === null ? (vault.history?.events || []) : heldEvents).filter(e => e.time <= windowEnd && e.time >= windowEnd - windowSeconds * 1000)
    function pauseHistory() {
        if (heldSamples !== null || !timeline.length) return
        cursorTime = newest
        heldEvents = (vault.history?.events || []).slice()
        heldSamples = (vault.history?.samples || []).slice()
    }
    function definition(id) {
        return (vault.inventory.models || []).find(r => r.id === id) || {};
    }
    function name(id) {
        return definition(id).name || id;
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
    spacing: 5
    readonly property bool showMemory: Theme.prefs.widgets.includes("memory")
    readonly property bool showSpeed: Theme.prefs.widgets.includes("speed")
    visible: showMemory || showSpeed
    Flow {
        Layout.fillWidth: true
        spacing: 5
        VaultUi.Heading { text: "Live performance"; font.pixelSize: 20; rightPadding: 12 }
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
        columns: page.wide ? 2 : 1; rowSpacing: 6; columnSpacing: 8
        HistoryChart {
            id: memoryChart
            visible: page.showMemory
            Layout.fillWidth: true; Layout.preferredWidth: 6
            implicitHeight: page.wide ? 194 : 187
            title: page.cap.pool === "gpu" ? "VRAM over time" : (page.cap.pool === "host" ? "System RAM" : "Memory") + " over time"
            unit: "GB"; memory: true; stale: !!vault.statusError
            samples: page.visibleSamples; windowSeconds: page.windowSeconds; windowEnd: page.windowEnd
            paused: page.heldSamples !== null; events: page.visibleEvents; series: page.series("observed")
        }
        HistoryChart {
            id: speedChart
            visible: page.showSpeed
            Layout.fillWidth: true; Layout.preferredWidth: 5
            implicitHeight: page.wide ? 194 : 174
            title: "Decode speed"; unit: "tok/s"; stale: !!vault.statusError
            samples: page.visibleSamples; windowSeconds: page.windowSeconds; windowEnd: page.windowEnd
            paused: page.heldSamples !== null; series: page.series("rates")
            emptyText: "Waiting for measured throughput"
        }
        PaneOrder { scope: "capacity.charts"; panes: [memoryChart,speedChart]; titles: ["Memory chart","Decode speed"] }
    }
}
