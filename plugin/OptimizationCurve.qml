import QtQuick
import QtQuick.Layouts
import "style"

ColumnLayout {
    id: graph
    required property var trials
    readonly property bool speed: trials.some(t => typeof t.measurement?.tokens_per_second === "number")
    readonly property var values: trials.map(t => t.status !== "passed" ? null :
        (speed ? t.measurement?.tokens_per_second : t.measurement?.elapsed_seconds) ?? null)
    readonly property real peak: Math.max(0,...values.filter(Number.isFinite))
    Layout.fillWidth: true
    VaultUi.Hint {
        Layout.fillWidth: true
        text: graph.peak ? (graph.speed ? "Combined output tokens per second" : "Generation time in seconds") + " by completed trial" : "The first successful trial will appear here."
    }
    Canvas {
        id: curve
        Layout.fillWidth: true; implicitHeight: graph.peak ? 145 : 42
        property var paintKey: [graph.values, width, height, Theme.text, Theme.cyan]
        onPaintKeyChanged: requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.reset()
            if (!graph.peak || width < 100) return
            const max = graph.peak * 1.1
            const x0 = 50, y0 = height - 21, w = width - x0 - 12, h = y0 - 9
            c.font = "10px sans-serif"
            for (let i = 0; i <= 3; ++i) {
                const y = y0 - h*i/3
                c.fillStyle = Theme.muted.toString(); c.textAlign = "right"
                c.fillText((max*i/3).toFixed(max < 5 ? 2 : 0), x0-6,y+3)
                c.strokeStyle = Theme.line.toString(); c.lineWidth = .6
                c.beginPath(); c.moveTo(x0,y); c.lineTo(x0+w,y); c.stroke()
            }
            let previous = null
            const step = Math.max(1, Math.ceil(graph.trials.length / Math.max(2, w / 45)))
            for (let i=0;i<graph.values.length;i++) {
                const x = x0 + (graph.values.length === 1 ? .5 : i / (graph.values.length-1))*w
                if (i%step === 0 || i === graph.values.length-1) {
                    c.textAlign="center"; c.fillStyle=Theme.muted.toString()
                    c.fillText("#"+(i+1),x,height-4)
                }
                const v = graph.values[i]
                if (!Number.isFinite(v)) { previous=null; continue }
                const y = y0 - h*v/max
                c.strokeStyle=Theme.cyan.toString(); c.lineWidth=2
                if (previous) { c.beginPath(); c.moveTo(previous[0],previous[1]); c.lineTo(x,y); c.stroke() }
                c.beginPath(); c.fillStyle=Theme.cyan.toString(); c.arc(x,y,3.2,0,2*Math.PI); c.fill()
                previous = [x,y]
            }
        }
        Accessible.role: Accessible.Graphic
        Accessible.name: graph.trials.map((t,i) => "Trial "+(i+1)+" "+(graph.values[i] ?? t.status)).join(", ")
    }
}
