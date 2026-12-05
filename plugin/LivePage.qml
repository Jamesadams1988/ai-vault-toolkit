import QtQuick
import QtQuick.Layouts
import "style"

VaultUi.Scroller {
    id: page
    required property var vault
    readonly property var cap: vault.inventory.capacity || {}
    readonly property var hw: vault.inventory.hardware || {}
    readonly property var rows: vault.runningModels
    property string inspected: ""
    readonly property var current: rows.find(r => r.id === inspected) || rows[0] || null
    function name(id) {
        const m = (vault.inventory.models || []).find(r => r.id === id);
        return m ? m.name : id;
    }
    function speed(v) {
        return typeof v === "number" ? Number(v.toFixed(1)) + " tok/s" : "Unmeasured";
    }
    function count(v) {
        return typeof v === "number" ? String(v) : "Unavailable";
    }
    function status(i) {
        return i.ready ? ((i.usage || {}).active_requests > 0 ? "Generating" : "Ready") : "Starting";
    }
    function series(field) {
        const lines = field === "observed" ? [
            {
                field: "total",
                color: Theme.text,
                label: "Measured total"
            },
            {
                field: "budget",
                color: Theme.muted,
                label: "Model budgets",
                dashed: true
            }
        ] : [];
        const seen = new Set();
        for (const sample of vault.history.samples) {
            for (const key of Object.keys(sample.sources)) {
                if (seen.has(key) || typeof sample[field][key] !== "number")
                    continue;
                seen.add(key);
                const source = sample.sources[key];
                lines.push({
                    id: key,
                    field: field,
                    color: vault.modelColor(source.model),
                    label: source.instance,
                    highlight: inspected === source.instance && current && current.model === source.model
                });
            }
        }
        return lines;
    }
    component Metric: VaultUi.Card {
        id: metric
        required property string title
        required property string value
        required property color ink
        property string glyph: "capacity"
        border.color: Qt.alpha(ink, 0.32 + Theme.glow * 0.25)
        color: Qt.tint(Theme.panel, Qt.alpha(ink, 0.035))
        NavGlyph {
            x: 11
            anchors.verticalCenter: parent.verticalCenter
            symbol: metric.glyph
            ink: metric.ink
        }
        Layout.fillWidth: true
        Layout.preferredWidth: 160
        implicitHeight: 61
        Column {
            anchors.verticalCenter: parent.verticalCenter
            x: 37
            spacing: 3
            VaultUi.Hint {
                text: metric.title
                color: Theme.muted
            }
            VaultUi.Section {
                text: metric.value
                color: metric.ink
                font.pixelSize: 18
            }
        }
    }
    ColumnLayout {
        width: page.availableWidth
        spacing: 12
        VaultUi.Heading {
            text: "Live performance"
        }
        VaultUi.Hint {
            visible: !!vault.statusError
            color: Theme.amber
            text: "Monitoring paused · showing the last successful reading"
        }
        GridLayout {
            Layout.fillWidth: true
            columns: page.availableWidth > 750 ? 4 : 2
            Metric {
                title: "GPU activity"
                glyph: "live"
                value: typeof page.hw.utilization === "number" ? page.hw.utilization + "%" : "Unavailable"
                ink: Theme.amber
            }
            Metric {
                title: "Measured in use"
                glyph: "live"
                value: vault.gib(page.cap.used_mib)
                ink: Theme.cyan
            }
            Metric {
                title: "Model budgets"
                value: vault.gib(page.cap.budget_mib)
                ink: Theme.violet
            }
            Metric {
                title: "Available to load"
                value: vault.gib(page.cap.available_mib)
                ink: Theme.cyan
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: page.availableWidth > 840 ? 2 : 1
            columnSpacing: 12
            rowSpacing: 12
            VaultUi.Card {
                Layout.fillWidth: true
                Layout.preferredWidth: 290
                Layout.maximumWidth: page.availableWidth > 840 ? 350 : 9999
                Layout.alignment: Qt.AlignTop
                implicitHeight: left.implicitHeight + 30
                ColumnLayout {
                    id: left
                    anchors.fill: parent
                    anchors.margins: 15
                    spacing: 9
                    VaultUi.Section {
                        text: vault.poolTitle() + " capacity"
                        font.pixelSize: 16
                    }
                    VaultUi.Hint {
                        text: page.hw.device_name || "Device unavailable"
                        Layout.fillWidth: true
                    }
                    CapacityGauge {
                        vault: page.vault
                        Layout.fillWidth: true
                        compact: page.availableWidth < 840
                        Layout.preferredHeight: compact || vault.appearance.display === "bar" ? 74 : 255
                        showLegend: false
                        onInspect: (modelId, instanceId) => page.inspected = instanceId || (page.rows.find(r => r.model === modelId) || {}).id || ""
                    }
                    Repeater {
                        model: page.cap.bands || []
                        RowLayout {
                            required property var modelData
                            Rectangle {
                                width: 9
                                height: 9
                                radius: 3
                                color: vault.modelColor(modelData.model)
                            }
                            VaultUi.Label {
                                Layout.fillWidth: true
                                text: modelData.instance
                                elide: Text.ElideMiddle
                                maximumLineCount: 1
                            }
                            VaultUi.Hint {
                                text: vault.gib(modelData.mib)
                            }
                        }
                    }
                    VaultUi.Rule {}
                    VaultUi.Hint {
                        text: "Protected headroom   " + vault.gib(page.cap.reserve_mib)
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 700
                Layout.alignment: Qt.AlignTop
                spacing: 10
                VaultUi.Hint {
                    visible: !Theme.prefs.widgets.length
                    text: "All Live widgets are hidden. Choose widgets in Settings."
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
        }
    }
    Component {
        id: memoryChart
        HistoryChart {
            title: page.vault.poolTitle() + " memory over time"
            unit: "GiB"
            stale: !!page.vault.statusError
            memory: true
            samples: page.vault.history.samples
            series: page.series("observed").map((l, i) => i === 0 ? Object.assign({}, l, {
                    label: "Measured total · GiB"
                }) : l)
        }
    }
    Component {
        id: speedChart
        HistoryChart {
            title: "Generation speed · tok/s"
            unit: "tok/s"
            stale: !!page.vault.statusError
            samples: page.vault.history.samples
            series: page.series("rates")
            emptyText: "Throughput unavailable for the current instances"
        }
    }
    Component {
        id: instanceCard
        VaultUi.Card {
            implicitHeight: instancesColumn.implicitHeight + 28
            ColumnLayout {
                id: instancesColumn
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8
                VaultUi.Section {
                    text: "Running instances"
                    font.pixelSize: 16
                }
                VaultUi.Hint {
                    visible: !page.rows.length
                    text: "No models are running."
                }
                Repeater {
                    model: page.rows
                    RowLayout {
                        id: run
                        required property var modelData
                        Layout.fillWidth: true
                        Rectangle {
                            width: 4
                            height: 30
                            radius: 2
                            color: vault.modelColor(run.modelData.model)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            VaultUi.Label {
                                text: page.name(run.modelData.model)
                                Layout.fillWidth: true
                            }
                            VaultUi.Hint {
                                text: run.modelData.id + "  ·  " + page.status(run.modelData)
                                Layout.fillWidth: true
                            }
                        }
                        VaultUi.Hint {
                            text: page.speed((run.modelData.usage || {}).decode_tps)
                        }
                        VaultUi.Action {
                            text: "Inspect"
                            selected: page.current && page.current.id === run.modelData.id
                            onClicked: page.inspected = run.modelData.id
                        }
                    }
                }
                ColumnLayout {
                    readonly property var row: page.current || {}
                    readonly property var usage: row.usage || {}
                    visible: !!page.current
                    Layout.fillWidth: true
                    VaultUi.Rule {}
                    VaultUi.Section {
                        text: parent.row.id || ""
                        color: vault.modelColor(parent.row.model)
                    }
                    VaultUi.Hint {
                        Layout.fillWidth: true
                        text: "Observed  " + vault.gib(parent.row.observed_mib) + "     ·     Active requests  " + page.count(parent.usage.active_requests) + "     ·     Queued  " + page.count(parent.usage.queued_requests)
                    }
                    VaultUi.Hint {
                        visible: !!parent.usage.rate_window
                        text: parent.usage.rate_window === "engine_lifetime" ? "Rate averaged over engine lifetime" : "Rate since the previous scrape"
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        VaultUi.Action {
                            text: "Model details"
                            onClicked: vault.manage(page.current.model)
                        }
                        VaultUi.Action {
                            text: "Open app"
                            visible: !!page.current && !!page.current.harness && page.current.ready
                            enabled: !vault.working
                            onClicked: vault.act(["open", page.current.harness, "--instance", page.current.id], "Opening app…")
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
        VaultUi.Card {
            implicitHeight: eventList.implicitHeight + 28
            ColumnLayout {
                id: eventList
                anchors.fill: parent
                anchors.margins: 14
                VaultUi.Section {
                    text: "Event timeline"
                    font.pixelSize: 16
                }
                VaultUi.Hint {
                    visible: !vault.history.events.length
                    text: "Waiting for the first sample."
                }
                Repeater {
                    model: vault.history.events.slice(0, 8)
                    RowLayout {
                        required property var modelData
                        Rectangle {
                            width: 7
                            height: 7
                            radius: 4
                            color: modelData.model ? vault.modelColor(modelData.model) : Theme.amber
                        }
                        VaultUi.Hint {
                            text: Qt.formatTime(new Date(modelData.time), "hh:mm:ss")
                        }
                        VaultUi.Label {
                            text: modelData.message
                            Layout.fillWidth: true
                        }
                    }
                }
            }
        }
    }
}
