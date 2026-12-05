import QtQuick
import QtQuick.Layouts
import "style"

ColumnLayout {
    id: gauge
    required property var vault
    property bool compact: false
    property bool showLegend: !compact
    property var preview: null
    readonly property var capacity: vault.inventory.capacity || ({})
    readonly property bool bar: compact || vault.appearance.display === "bar"
    readonly property bool labels: vault.appearance.labels !== false
    readonly property real total: numeric(capacity.total_mib) ? capacity.total_mib : 0
    readonly property string poolName: capacity.pool === "shared" ? "Shared memory" :
                                       capacity.pool === "host" ? "System RAM" : capacity.pool === "gpu" ? "GPU memory" : "Memory"
    readonly property bool blocked: !!preview && preview.state === "conflict"
    readonly property color previewColor: blocked ? Theme.red : vault.modelColor((preview && preview.model) || vault.previewId || "")
    readonly property bool previewFits: !!preview && preview.state === "fits" && preview.pool === capacity.pool
    readonly property bool short: blocked && preview.limiting_pool === capacity.pool
    readonly property var parts: makeParts()
    readonly property real modelLimit: Math.max(0, total - (numeric(capacity.reserve_mib) ? capacity.reserve_mib : 0))
    readonly property real overBudget: total && numeric(capacity.budget_mib) ? Math.max(0, capacity.budget_mib - modelLimit) : 0
    signal inspect(string modelId, string instanceId)
    spacing: 7

    function numeric(value) { return typeof value === "number" && Number.isFinite(value) && value >= 0 }
    function modelName(id) {
        const row = (vault.inventory.models || []).find(m => m.id === id)
        return row ? row.name || id : id
    }
    function makeParts() {
        const items = []
        function add(label, size, tint, role, model, instance) {
            if (numeric(size) && size > 0)
                items.push({label: label, size: size, tint: String(tint), role: role, model: model || "", instance: instance || ""})
        }
        for (const b of capacity.bands || [])
            add(modelName(b.model), b.mib, vault.modelColor(b.model), "model", b.model, b.instance)
        add("Other usage", capacity.external_mib, Theme.muted, "other")
        const free = capacity.available_mib
        const requested = preview && numeric(preview.required_mib) ? preview.required_mib : 0
        if ((previewFits || short) && numeric(free))
            add("Preview", Math.min(free, requested), previewColor, "preview", (preview && preview.model) || vault.previewId)
        const remaining = (previewFits || short) && numeric(free) ? Math.max(0, free - requested) : free
        add("Available", remaining, Theme.cyan, "free")
        add("Protected", capacity.reserve_mib, Theme.muted, "reserve")
        // Pin protected memory to the rim. Overcommitted bands keep their real budget in the
        // legend; only the portion inside the model limit can occupy space in the vessel.
        let used = 0
        for (const p of items) {
            p.start = p.role === "reserve" ? modelLimit : used
            p.end = Math.min(p.start + p.size, p.role === "reserve" ? total : modelLimit)
            used = p.end
        }
        return items
    }

    Item {
        id: figure
        Layout.fillWidth: true
        implicitHeight: gauge.bar ? (gauge.compact ? 24 : 44) : (Theme.compact ? 202 : 250)
        Accessible.role: Accessible.Graphic
        Accessible.name: gauge.poolName + ", " + gauge.vault.gib(gauge.capacity.total_mib) + " total"
        Accessible.description: gauge.parts.map(p => p.label + " " + gauge.vault.gib(p.size)).join(", ")
        Canvas {
            id: surface
            objectName: "capacityBandDrawing"
            readonly property real vesselWidth: gauge.bar ? Math.max(1, width - 2) : Math.min(width * 0.82, 224)
            readonly property real leftEdge: Math.round((width - vesselWidth) / 2)
            readonly property real rimHeight: gauge.bar ? 0 : Math.min(10, vesselWidth / 13)
            readonly property real topEdge: gauge.bar ? 1 : rimHeight + 3
            readonly property real vesselHeight: Math.max(1, height - 2 * topEdge)
            anchors.fill: parent
            property var styleKey: [gauge.parts, gauge.total, gauge.bar, gauge.labels, gauge.short, gauge.blocked, Theme.raised,
                                    Theme.text, Theme.line, Theme.glow, gauge.vault.appearance.theme]
            onStyleKeyChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            // The geometry uses the actual pool total as its sole scale. Missing measurements leave the
            // vessel unfilled. The reserve stays above the model limit even while previewing an addition.
            function rgba(color, opacity) { return Qt.alpha(color, opacity).toString() }
            function hatch(ctx, x, y, w, h, color) {
                ctx.save()
                ctx.beginPath(); ctx.rect(x, y, w, h); ctx.clip()
                ctx.strokeStyle = color; ctx.lineWidth = 1; ctx.beginPath()
                for (let i = -h; i < w; i += 8) {
                    ctx.moveTo(x + i, y + h); ctx.lineTo(x + i + h, y)
                }
                ctx.stroke(); ctx.restore()
            }
            function bandAt(px, py) {
                if (!gauge.total || px < leftEdge || px > leftEdge + vesselWidth ||
                    py < topEdge || py > topEdge + vesselHeight) return null
                const fraction = gauge.bar ? (px - leftEdge) / vesselWidth : 1 - (py - topEdge) / vesselHeight
                const amount = fraction * gauge.total
                return gauge.parts.find(p => amount >= p.start && amount < p.end && !!p.model) || null
            }
            TapHandler {
                onTapped: event => {
                    const part = surface.bandAt(event.position.x, event.position.y)
                    if (part) gauge.inspect(part.model, part.instance)
                }
            }
            onPaint: {
                const c = getContext("2d")
                c.reset()
                const bar = gauge.bar
                const w = vesselWidth
                const x = leftEdge
                const rim = rimHeight
                const y = topEdge
                const h = vesselHeight
                const ink = Theme.text.toString()
                c.fillStyle = Theme.raised.toString()
                c.fillRect(x, y, w, h)
                if (!bar) {
                    c.beginPath(); c.ellipse(x, y + h - rim, w, 2*rim)
                    c.fill()
                }
                for (const p of gauge.parts) {
                    if (gauge.total <= 0 || p.end <= p.start) continue
                    const cursor = p.start / gauge.total
                    const fraction = (p.end - p.start) / gauge.total
                    const sx = bar ? x + cursor*w : x
                    const sy = bar ? y : y + (1 - cursor - fraction)*h
                    const sw = bar ? fraction*w : w
                    const sh = bar ? h : fraction*h
                    const active = p.role === "model" || p.role === "preview"
                    const previewPart = p.role === "preview"
                    const empty = p.role === "free"
                    const grad = c.createLinearGradient(sx, sy, sx + sw, sy)
                    grad.addColorStop(0, rgba(p.tint, active ? 0.85 : empty ? 0.03 : 0.22))
                    grad.addColorStop(0.26, rgba(p.tint, active ? 0.48 : empty ? 0.025 : 0.12))
                    grad.addColorStop(1, rgba(p.tint, active ? 0.71 : empty ? 0.045 : 0.24))
                    c.fillStyle = grad
                    if (!bar && cursor === 0) {
                        c.beginPath(); c.ellipse(sx, y + h - rim, w, 2*rim); c.fill()
                    }
                    c.fillRect(sx, sy, sw, sh)
                    if (p.role === "reserve" || previewPart)
                        hatch(c, sx, sy, sw, sh, rgba(p.tint, previewPart ? 0.65 : 0.38))
                    c.beginPath()
                    if (bar) { c.moveTo(sx, sy); c.lineTo(sx, sy+sh) }
                    else { c.moveTo(sx, sy); c.bezierCurveTo(sx+sw*0.22,sy+rim*0.7,sx+sw*0.78,sy+rim*0.7,sx+sw,sy) }
                    c.lineWidth = active ? 1.5 : 1
                    c.strokeStyle = rgba(p.tint, active ? 0.9 : 0.45)
                    c.stroke()
                    if (gauge.labels && !gauge.compact && ((bar && sw > 76) || (!bar && sh >= 27))) {
                        c.save()
                        c.beginPath(); c.rect(sx,sy,sw,sh); c.clip()
                        c.textAlign = "center"; c.textBaseline = "middle"
                        c.font = "600 12px sans-serif"; c.fillStyle = ink
                        const value = p.size - (p.end - p.start) > 0.001 ? "Exceeds capacity" : gauge.vault.gib(p.size)
                        const middle = sy + sh/2 + 1
                        const title = p.role === "preview" && p.model ? "Preview · " + gauge.modelName(p.model) : p.label
                        const label = title + "  " + value
                        if (!bar && sh >= 39 && (active || p.role === "reserve")) {
                            let name = title
                            while (name.length && c.measureText(name + "…").width > sw - 14)
                                name = name.slice(0, -1)
                            c.fillText(name === title ? name : name + "…", sx + sw/2, middle - 7)
                            c.font = "11px sans-serif"
                            c.fillText(value, sx + sw/2, middle + 8)
                        } else {
                            c.fillText(c.measureText(label).width + 8 < sw ? label : value, sx + sw/2, middle)
                        }
                        c.restore()
                    }
                }
                c.beginPath()
                if (bar) c.rect(x, y, w, h)
                else {
                    c.moveTo(x,y); c.lineTo(x,y+h)
                    c.bezierCurveTo(x+w*0.04,y+h+rim*1.3,x+w*0.96,y+h+rim*1.3,x+w,y+h)
                    c.lineTo(x+w,y)
                    c.moveTo(x+w,y); c.ellipse(x,y-rim,w,rim*2)
                }
                if (gauge.blocked && Theme.glow > 0) {
                    c.strokeStyle = rgba(Theme.red, Theme.glow * 0.17)
                    c.lineWidth = 9; c.stroke()
                    c.strokeStyle = rgba(Theme.red, Theme.glow * 0.32)
                    c.lineWidth = 5; c.stroke()
                }
                c.strokeStyle = rgba(gauge.blocked ? Theme.red : Theme.muted, gauge.blocked ? 1.0 : 0.8)
                c.lineWidth = gauge.blocked ? 2 : 1
                c.stroke()
            }
        }
    }
    VaultUi.Hint {
        visible: gauge.overBudget > 0
        text: "Model budgets exceed the limit by " + gauge.vault.gib(gauge.overBudget)
        color: Theme.red
        Layout.fillWidth: true
    }
    VaultUi.Hint {
        visible: gauge.total <= 0
        text: "Capacity reading unavailable"
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
    }
    GridLayout {
        visible: gauge.showLegend
        Layout.fillWidth: true
        columns: gauge.width > 480 ? 2 : 1
        columnSpacing: 15
        rowSpacing: 3
        Repeater {
            model: gauge.showLegend ? gauge.parts : []
            delegate: RowLayout {
                id: legend
                required property var modelData
                Layout.fillWidth: true
                spacing: 7
                Rectangle {
                    implicitWidth: 8; implicitHeight: 8; radius: 2
                    color: modelData.role === "free" ? "transparent" : modelData.tint
                    border.color: modelData.tint
                }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    text: modelData.label
                    maximumLineCount: 1
                    elide: Text.ElideRight
                }
                VaultUi.Hint { text: gauge.vault.gib(modelData.size) }
                TapHandler { enabled: !!legend.modelData.model; onTapped: gauge.inspect(legend.modelData.model, legend.modelData.instance) }
            }
        }
    }
}
