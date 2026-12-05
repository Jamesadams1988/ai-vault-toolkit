import QtQuick
import QtQuick.Layouts
import "style"
import "CapacityPaint.js" as Paint

ColumnLayout {
    id: gauge
    required property var vault
    property bool compact: false
    property bool callouts: false
    property bool richBar: false
    property int cylinderHeight: Theme.compact ? 216 : 260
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
        // Pin protected memory to the top. Overcommitted bands keep their real budget in the
        // legend; only the portion inside the model limit can fill the vessel.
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
        implicitHeight: gauge.compact ? 74 : gauge.cylinderHeight
        Accessible.role: Accessible.Graphic
        Accessible.name: gauge.poolName + ", " + gauge.vault.formatMemory(gauge.capacity.total_mib) + " total"
        Accessible.description: gauge.parts.map(p => p.label + " " + gauge.vault.formatMemory(p.size)).join(", ")
        Canvas {
            id: surface
            objectName: "capacityBandDrawing"
            readonly property real vesselWidth: gauge.bar ? Math.min(width - 2, gauge.compact ? 18 : 40) :
                Math.max(10, Math.min(width * .78, width - (gauge.labels && width >= 155 ? 82 : 12), height * 1.16))
            readonly property real leftEdge: Math.round((width - vesselWidth) / 2)
            readonly property real rimHeight: gauge.bar ? 0 : Math.max(3, Math.min(18, vesselWidth * .085))
            readonly property real topEdge: (gauge.compact ? 2 : 7) + rimHeight
            readonly property real vesselHeight: Math.max(1, height - 2 * topEdge)
            anchors.fill: parent
            property var styleKey: [gauge.parts, gauge.total, gauge.bar, gauge.labels, gauge.short, Theme.bg, Theme.text, Theme.line, Theme.glow, vesselWidth]
            onStyleKeyChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            function bandAt(px, py) {
                if (!gauge.total || px < leftEdge || px > leftEdge + vesselWidth) return null
                const radiusX = (px - leftEdge) / vesselWidth * 2 - 1
                const curve = rimHeight * Math.sqrt(Math.max(0, 1 - radiusX * radiusX))
                const fraction = 1 - (py - topEdge - curve) / vesselHeight
                if (fraction < 0 || fraction >= 1) return null
                const amount = fraction * gauge.total
                return gauge.parts.find(p => amount >= p.start && amount < p.end && !!p.model) || null
            }
            TapHandler {
                onTapped: event => {
                    const part = surface.bandAt(event.position.x, event.position.y)
                    if (part) gauge.inspect(part.model, part.instance)
                }
            }
            onPaint: Paint.draw(getContext("2d"),gauge,surface,Theme)
        }
    }
    VaultUi.Hint {
        visible: gauge.overBudget > 0
        text: "Model budgets exceed the limit by " + gauge.vault.formatMemory(gauge.overBudget)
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
                    text: modelData.role === "reserve" ? "Protected headroom" : modelData.role === "preview" ? "Proposed · " + gauge.modelName(modelData.model) : modelData.label
                    wrapMode: Text.Wrap
                }
                VaultUi.Hint { text: gauge.vault.formatMemory(modelData.size) }
                TapHandler { enabled: !!legend.modelData.model; onTapped: gauge.inspect(legend.modelData.model, legend.modelData.instance) }
            }
        }
    }
}
