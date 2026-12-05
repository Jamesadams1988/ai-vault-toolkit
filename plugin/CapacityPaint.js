.pragma library
.import "ModelFormat.js" as Format
.import "LiveSeries.js" as Plot

function draw(ctx, gauge, surface, theme) {
    ctx.reset()
    const x = surface.leftEdge
    const y = surface.topEdge
    const w = surface.vesselWidth
    const h = surface.vesselHeight
    if (h < 1 || w < 1) return

    function level(amount) { return y + h * (1 - amount / gauge.total) }
    ctx.fillStyle = theme.bg
    ctx.fillRect(x, y, w, h)
    ctx.font = "bold 12px sans-serif"
    ctx.textAlign = "center"
    ctx.textBaseline = "middle"
    for (const part of gauge.parts) {
        if (!gauge.total || part.end <= part.start) continue
        const top = level(part.end)
        const bottom = level(part.start)
        const gap = bottom - top > 2 ? 1 : 0
        const tint = part.role === "reserve" ? theme.muted : part.tint
        const swatch = ctx.createLinearGradient(x, top, x + w, top)
        const opacity = part.role === "free" ? .12 : part.role === "other" || part.role === "reserve" ? .33 : .88
        swatch.addColorStop(0, Qt.tint(theme.bg, Qt.alpha(tint, opacity)).toString())
        swatch.addColorStop(1, Qt.tint(theme.bg, Qt.alpha(tint, opacity * .72)).toString())
        ctx.fillStyle = swatch
        ctx.fillRect(x, top, w, Math.max(0, bottom - top - gap))
        ctx.fillStyle = Qt.alpha(tint, .95)
        ctx.fillRect(x, top, Math.min(3, w), Math.max(0, bottom - top - gap))
        if (part.role === "reserve" || part.role === "preview") {
            ctx.save()
            ctx.beginPath()
            ctx.rect(x, top, w, bottom - top)
            ctx.clip()
            ctx.beginPath()
            for (let line = x - (bottom - top); line < x + w; line += 8) {
                ctx.moveTo(line, bottom)
                ctx.lineTo(line + bottom - top, top)
            }
            ctx.strokeStyle = Qt.alpha(tint, .35)
            ctx.lineWidth = 1
            ctx.stroke()
            ctx.restore()
        }
        if (gauge.labels && !gauge.bar && bottom - top >= 22) {
            const label = gauge.vault.formatMemory(part.size)
            if (ctx.measureText(label).width + 10 <= w) {
                ctx.fillStyle = part.role === "model" && !theme.light ? "#ffffff" : theme.text
                ctx.fillText(label, x + w / 2, (bottom + top) / 2)
            }
        }
    }
    ctx.strokeStyle = gauge.short ? theme.red : theme.line
    ctx.lineWidth = gauge.short ? 2 : 1
    ctx.strokeRect(x + .5, y + .5, w - 1, h - 1)
    if (gauge.compact || !gauge.total || !gauge.labels) return

    const totalGB = Format.gigabytesFromMib(gauge.total)
    const step = Plot.scale(totalGB, 3).step
    const ticks = [0]
    for (let v = step; v < totalGB - step * .4; v += step) ticks.push(v)
    ticks.push(totalGB)
    ctx.font = "11px sans-serif"
    ctx.textAlign = "right"
    ctx.fillStyle = theme.muted
    for (const v of ticks) {
        const label = Format.formatGigabytes(v)
        if (ctx.measureText(label).width + 8 > x) continue
        const at = y + h * (1 - v / totalGB)
        ctx.fillText(label, x - 8, at)
        ctx.fillRect(x - 5, at, 4, 1)
    }
}
