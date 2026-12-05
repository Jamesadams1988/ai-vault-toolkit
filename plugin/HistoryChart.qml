import QtQuick
import QtQuick.Layouts
import "style"

VaultUi.Card {
    id: chart
    required property string title
    required property string unit
    required property var samples
    required property var series
    property string emptyText: "Waiting for a measured sample"
    property bool memory: false
    property bool stale: false
    Layout.fillWidth: true
    implicitHeight: Theme.compact ? 155 : 176
    function read(sample, line) {
        let value = line.field === "total" || line.field === "budget" ? sample[line.field] : (sample[line.field] || {})[line.id];
        return typeof value === "number" && Number.isFinite(value) ? (memory ? value / 1024 : value) : null;
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 13
        spacing: 4
        RowLayout {
            Layout.fillWidth: true
            VaultUi.Section {
                text: chart.title
                Layout.fillWidth: true
            }
            VaultUi.Hint {
                text: "Last 5 min"
            }
        }
        Canvas {
            id: plot
            Layout.fillWidth: true
            Layout.fillHeight: true
            property color grid: Theme.line
            property color muted: Theme.muted
            onGridChanged: requestPaint()
            onMutedChanged: requestPaint()
            Connections {
                target: chart
                function onStaleChanged() {
                    plot.requestPaint();
                }
                function onSamplesChanged() {
                    plot.requestPaint();
                }
                function onSeriesChanged() {
                    plot.requestPaint();
                }
            }
            onPaint: {
                const c = getContext("2d");
                c.reset();
                const left = 43, right = width - 5, top = 8, bottom = height - 17;
                if (right <= left || bottom <= top)
                    return;
                const samples = chart.samples, lines = chart.series;
                let peak = 0, valid = false;
                for (const s of samples)
                    for (const line of lines) {
                        const v = chart.read(s, line);
                        if (v !== null) {
                            peak = Math.max(peak, v);
                            valid = true;
                        }
                    }
                const topValue = peak > 0 ? Math.max(1, Math.ceil(peak * 1.08)) : 1;
                c.font = "10px sans-serif";
                c.lineWidth = 1;
                c.strokeStyle = grid;
                c.fillStyle = muted;
                for (let i = 0; i <= 2; i++) {
                    const y = top + (bottom - top) * i / 2;
                    c.beginPath();
                    c.moveTo(left, y);
                    c.lineTo(right, y);
                    c.stroke();
                    if (valid)
                        c.fillText(String(Math.round(topValue * (1 - i / 2) * 10) / 10), 2, y + 4);
                }
                const age = samples.length ? Math.max(5, Math.min(300, Math.ceil((samples[samples.length - 1].time - samples[0].time) / 1000))) : 300;
                c.fillText(age >= 295 ? "−5 min" : "−" + age + " s", left, bottom + 14);
                c.fillText(chart.stale ? "Last sample" : "Now", right - (chart.stale ? 60 : 23), bottom + 14);
                if (!valid) {
                    c.font = "12px sans-serif";
                    c.fillText(chart.emptyText, left + 10, (bottom + top) / 2 - 5);
                    return;
                }
                const end = samples[samples.length - 1].time;
                for (const line of lines) {
                    if (line.field === "total") {
                        const wash = c.createLinearGradient(0, top, 0, bottom);
                        wash.addColorStop(0, Qt.alpha(line.color, 0.17).toString());
                        wash.addColorStop(1, Qt.alpha(line.color, 0.015).toString());
                        c.fillStyle = wash;
                        let start = null, last = null, stamp = null;
                        function closeArea() {
                            if (start !== null) {
                                c.lineTo(last, bottom);
                                c.lineTo(start, bottom);
                                c.closePath();
                                c.fill();
                            }
                            start = null;
                        }
                        for (const sample of samples) {
                            const value = chart.read(sample, line);
                            if (stamp !== null && sample.time - stamp > 12000)
                                closeArea();
                            if (value === null) {
                                closeArea();
                                continue;
                            }
                            const x = right - (end - sample.time) / (age * 1000) * (right - left);
                            const y = bottom - value / topValue * (bottom - top);
                            if (start === null) {
                                c.beginPath();
                                c.moveTo(x, y);
                                start = x;
                            } else
                                c.lineTo(x, y);
                            last = x;
                            stamp = sample.time;
                        }
                        closeArea();
                    }
                    c.strokeStyle = line.color;
                    c.fillStyle = line.color;
                    c.lineWidth = line.highlight ? 3.4 : line.field === "total" ? 2.6 : 1.8;
                    c.setLineDash(line.dashed ? [4, 4] : []);
                    c.beginPath();
                    let previous = null;
                    for (const s of samples) {
                        const value = chart.read(s, line);
                        if (value === null) {
                            previous = null;
                            continue;
                        }
                        const x = right - (end - s.time) / (age * 1000) * (right - left), y = bottom - (value / topValue) * (bottom - top);
                        if (previous === null || s.time - previous > 12000) {
                            c.moveTo(x, y);
                            c.fillRect(x - 1.3, y - 1.3, 2.6, 2.6);
                        } else
                            c.lineTo(x, y);
                        previous = s.time;
                    }
                    c.stroke();
                }
            }
        }
        Flow {
            Layout.fillWidth: true
            spacing: 10
            Repeater {
                model: chart.series
                Row {
                    required property var modelData
                    spacing: 5
                    Rectangle {
                        width: 12
                        height: 3
                        radius: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: modelData.color
                    }
                    VaultUi.Hint {
                        text: modelData.label
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
