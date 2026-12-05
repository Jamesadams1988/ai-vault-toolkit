import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "LiveSeries.js" as Data
import "ModelFormat.js" as Format

Item {
    id: chart
    required property string title
    required property string unit
    required property var samples
    required property var series
    property var events: []
    property string emptyText: "Waiting for a measured sample"
    property bool memory: false
    property int windowSeconds: 300
    property double windowEnd: 0
    property bool paused: false
    property bool stale: false
    readonly property bool sideLegend: width >= 560
    readonly property var traces: Data.build(samples, series, memory)
    readonly property var legend: traces.tracks.filter(t => t.line.field !== "total")
    readonly property var total: traces.tracks.find(t => t.line.field === "total")
    Layout.fillWidth: true
    implicitHeight: (memory ? 248 : 120) + (sideLegend ? 0 : 45)
    function value(v) {
        if (memory) return Format.formatGigabytes(v);
        return typeof v === "number" ? Number(v.toFixed(1)) + " " + unit : "Unmeasured";
    }
    Surface {
        anchors.fill: parent
        neutral: true
        radius: 8
    }
    GridLayout {
        anchors.fill: parent
        anchors.margins: 10
        columns: chart.sideLegend ? 2 : 1
        rowSpacing: 3
        columnSpacing: 12
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 2
            RowLayout {
                Layout.fillWidth: true
                VaultUi.Section {
                    text: chart.title
                    font.pixelSize: 16
                    Layout.fillWidth: true
                }
                VaultUi.Hint {
                    text: chart.paused ? "Paused · " + Qt.formatTime(new Date(chart.windowEnd), "hh:mm:ss") : chart.stale ? "Last reading" : chart.windowSeconds / 60 + " min"
                    font.pixelSize: 11
                }
            }
            Canvas {
                id: plot
                Layout.fillWidth: true
                Layout.fillHeight: true
                antialiasing: true
                readonly property var paintKey: [chart.traces, chart.windowSeconds, chart.windowEnd, chart.paused, chart.stale, chart.events, Theme.glow, Theme.light, Theme.line, width, height]
                onPaintKeyChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d");
                    c.reset();
                    const l = chart.memory ? 46 : 54, r = width - 5, t = 10, b = height - 18;
                    if (r <= l || b <= t)
                        return;
                    const paper = Theme.light ? "#ffffff" : "#080d13";
                    c.fillStyle = paper;
                    c.fillRect(l, t, r - l, b - t);
                    const data = chart.traces, ticks = Data.scale(data.peak, chart.memory ? 7 : 4);
                    const newest = chart.windowEnd || (chart.samples.length ? chart.samples[chart.samples.length - 1].time : Date.now());
                    const age = chart.windowSeconds;
                    const start = newest - age * 1000;
                    const X = time => l + (time - start) / (age * 1000) * (r - l);
                    const Y = val => b - val / ticks.top * (b - t);
                    const rgba = (tint, a) => Qt.alpha(tint, a).toString();
                    c.font = "11px sans-serif";
                    c.fillStyle = Theme.muted;
                    c.lineWidth = 1;
                    for (let i = 0; i <= Math.round(ticks.top / ticks.step); i++) {
                        const v = i * ticks.step, y = Y(v);
                        c.strokeStyle = rgba(Theme.line, .68);
                        c.beginPath();
                        c.moveTo(l, y);
                        c.lineTo(r, y);
                        c.stroke();
                        if (data.valid) {
                            c.textAlign = "right";
                            c.fillText(chart.memory ? Format.formatGigabytes(v) : Number(v.toFixed(2)) + " " + chart.unit, l - 5, y + 3);
                        }
                    }
                    for (let i = 0; i <= 5; i++) {
                        const x = l + (r - l) * i / 5;
                        c.strokeStyle = rgba(Theme.line, .34);
                        c.beginPath();
                        c.moveTo(x, t);
                        c.lineTo(x, b);
                        c.stroke();
                        const sec = Math.round(age * (1 - i / 5));
                        const label = i === 5 ? (chart.paused ? "Cursor" : chart.stale ? "Last" : "Now") : "−" + (sec >= 60 ? Math.floor(sec / 60) + ":" + String(sec % 60).padStart(2, "0") : sec + "s");
                        c.textAlign = i === 0 ? "left" : i === 5 ? "right" : "center";
                        c.fillStyle = Theme.muted;
                        c.fillText(label, x, b + 14);
                    }
                    c.textAlign = "left";
                    if (!data.valid) {
                        c.fillStyle = Theme.muted;
                        c.fillText(chart.emptyText, l + 8, t + (b - t) / 2);
                        return;
                    }
                    c.save();
                    c.beginPath();
                    c.rect(l - 2, t - 2, r - l + 4, b - t + 4);
                    c.clip();
                    const ordered = data.tracks.filter(tr => tr.line.field === "observed").concat(data.tracks.filter(tr => tr.line.field !== "observed"));
                    for (const tr of ordered) {
                        const line = tr.line;
                        for (const run of tr.runs) {
                            function strokeTop() {
                                c.beginPath();
                                c.moveTo(X(run[0].time), Y(run[0].high));
                                for (let i = 1; i < run.length; i++)
                                    c.lineTo(X(run[i].time), Y(run[i].high));
                            }
                            if (line.field === "observed" && run.length > 1) {
                                const high = Math.min(...run.map(p => Y(p.high))), low = Math.max(...run.map(p => Y(p.low)));
                                const fill = c.createLinearGradient(0, high, 0, Math.max(high + 1, low));
                                fill.addColorStop(0, rgba(line.color, .76));
                                fill.addColorStop(1, rgba(line.color, .27));
                                strokeTop();
                                for (let i = run.length - 1; i >= 0; i--)
                                    c.lineTo(X(run[i].time), Y(run[i].low));
                                c.closePath();
                                c.fillStyle = fill;
                                c.fill();
                            }
                            c.setLineDash(line.dashed ? [5, 4] : []);
                            if (!line.dashed && line.field !== "total" && Theme.glow > 0 && run.length > 1) {
                                strokeTop();
                                c.lineWidth = 5;
                                c.strokeStyle = rgba(line.color, .19 * Theme.glow);
                                c.stroke();
                            }
                            if (run.length === 1) {
                                c.beginPath();
                                c.fillStyle = line.color;
                                c.arc(X(run[0].time), Y(run[0].high), 1.8, 0, 2 * Math.PI);
                                c.fill();
                            } else {
                                strokeTop();
                                c.lineWidth = line.highlight ? 2.5 : line.field === "total" ? 1 : 1.7;
                                c.strokeStyle = rgba(line.color, line.field === "total" ? .8 : 1);
                                c.stroke();
                            }
                        }
                    }
                    c.restore();
                    c.setLineDash([]);
                    if (chart.memory && chart.events.length && r - l > 335) {
                        const markers = chart.events.filter(e => e.time >= start && e.time <= newest && e.model).slice(0, 2).reverse();
                        let lastEnd = -1;
                        for (const e of markers) {
                            const nearest = chart.samples.reduce((a, s) => Math.abs(s.time - e.time) < Math.abs(a.time - e.time) ? s : a, chart.samples[0]);
                            if (!nearest || typeof nearest.total !== "number")
                                continue;
                            const text = e.message.split(" · ")[0], w = c.measureText(text).width + 12;
                            const x = X(e.time), y = Y(Format.gigabytesFromMib(nearest.total));
                            const bx = Math.max(l + 2, Math.min(x - w / 2, r - w)), by = Math.max(t + 1, y - 28);
                            if (bx <= lastEnd + 4)
                                continue;
                            lastEnd = bx + w;
                            c.fillStyle = paper;
                            c.fillRect(bx, by, w, 15);
                            c.strokeStyle = Theme.muted;
                            c.lineWidth = .8;
                            c.strokeRect(bx, by, w, 15);
                            c.beginPath();
                            c.moveTo(x, by + 15);
                            c.lineTo(x, y);
                            c.stroke();
                            c.fillStyle = Theme.text;
                            c.fillText(text, bx + 6, by + 11);
                        }
                    }
                }
            }
        }
        ColumnLayout {
            Layout.preferredWidth: chart.sideLegend ? Math.min(176, chart.width * .22) : chart.width - 20
            Layout.fillWidth: !chart.sideLegend
            Layout.alignment: Qt.AlignVCenter
            spacing: 4
            VaultUi.Hint {
                visible: chart.memory && chart.sideLegend
                text: "Latest readings"
                font.pixelSize: 11
            }
            Controls.ScrollView {
                id: keyScroll
                visible: chart.legend.length > 0
                Layout.fillWidth: true
                contentWidth: availableWidth
                clip: true
                Layout.preferredHeight: Math.min(rows.implicitHeight, chart.sideLegend ? (chart.memory ? 168 : 82) : 29)
                Controls.ScrollBar.horizontal.policy: Controls.ScrollBar.AlwaysOff
                Column {
                    id: rows
                    width: keyScroll.availableWidth
                    spacing: 3
                    Repeater {
                        model: chart.legend
                        RowLayout {
                            id: item
                            required property var modelData
                            width: rows.width
                            spacing: 5
                            Rectangle {
                                width: 12
                                height: item.modelData.line.dashed ? 2 : 7
                                radius: 2
                                color: item.modelData.line.color
                            }
                            VaultUi.Hint {
                                text: item.modelData.line.label
                                Layout.fillWidth: true
                                wrapMode: Text.WrapAnywhere
                                font.pixelSize: 11
                                color: Theme.text
                            }
                            VaultUi.Hint {
                                text: chart.value(item.modelData.latest)
                                font.pixelSize: 11
                            }
                        }
                    }
                }
            }
            VaultUi.Hint {
                visible: !chart.memory && !chart.legend.length && chart.sideLegend
                text: "No rate reported"
                font.pixelSize: 11
            }
            VaultUi.Rule {
                visible: !!chart.total && chart.sideLegend
            }
            VaultUi.Label {
                visible: !!chart.total && chart.sideLegend
                text: "Total  " + chart.value(chart.total && chart.total.latest)
                font.pixelSize: 13
                font.bold: true
            }
        }
    }
}
