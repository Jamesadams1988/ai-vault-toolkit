.pragma library
.import "ModelFormat.js" as Format
.import "LiveSeries.js" as Plot

// Every liquid surface uses the same projected half-ellipse as the front of the glass.
function front(ctx, x, cy, width, rim, reverse) {
    const middle = x + width / 2
    const side = width * .276142375, vertical = rim * .55228475
    if (reverse) {
        ctx.bezierCurveTo(x + width, cy + vertical, middle + side, cy + rim, middle, cy + rim)
        ctx.bezierCurveTo(middle - side, cy + rim, x, cy + vertical, x, cy)
    } else {
        ctx.bezierCurveTo(x, cy + vertical, middle - side, cy + rim, middle, cy + rim)
        ctx.bezierCurveTo(middle + side, cy + rim, x + width, cy + vertical, x + width, cy)
    }
}

function shape(ctx, x, w, top, bottom, rim) {
    ctx.beginPath()
    if (!rim) { ctx.rect(x, top, w, bottom - top); return }
    ctx.moveTo(x, top)
    front(ctx, x, top, w, rim, false)
    ctx.lineTo(x + w, bottom)
    front(ctx, x, bottom, w, rim, true)
    ctx.closePath()
}

function lip(ctx, x, w, y, rim) {
    ctx.beginPath()
    ctx.moveTo(x, y)
    if (rim) front(ctx, x, y, w, rim, false)
    else ctx.lineTo(x + w, y)
}

function draw(ctx, gauge, surface, theme) {
    ctx.reset()
    const x = surface.leftEdge, y = surface.topEdge, w = surface.vesselWidth
    const h = surface.vesselHeight, rim = surface.rimHeight
    if (h < 2 || w < 2) return
    const level = amount => y + h * (1 - amount / gauge.total)
    const blend = (base, tint, amount) => Qt.tint(base, Qt.alpha(tint, amount)).toString()
    const glass = theme.light ? "#e5edf4" : "#101a26"
    shape(ctx, x, w, y, y + h, rim)
    ctx.fillStyle = glass
    ctx.fill()
    for (const part of gauge.parts) {
        if (!gauge.total || part.end <= part.start) continue
        const top = level(part.end), bottom = level(part.start)
        const free = part.role === "free", protectedArea = part.role === "reserve"
        const tint = free ? theme.cyan : protectedArea ? theme.muted : part.tint
        const strength = free ? .095 : protectedArea ? .24 : part.role === "other" ? .40 : .89
        shape(ctx, x, w, top, bottom, rim)
        ctx.save()
        ctx.clip()
        const swatch = ctx.createLinearGradient(x, 0, x + w, 0)
        swatch.addColorStop(0, blend(glass, tint, strength * .65))
        swatch.addColorStop(.10, blend(glass, tint, strength))
        swatch.addColorStop(.29, blend(blend(glass,tint,strength), "#ffffff", theme.light ? .08 : .12))
        swatch.addColorStop(.60, blend(glass, tint, strength * .76))
        swatch.addColorStop(.89, blend(glass, tint, strength * .46))
        swatch.addColorStop(1, blend(glass, tint, strength * .77))
        ctx.fillStyle = swatch
        ctx.fillRect(x, top, w, bottom - top + rim + 1)
        if (protectedArea || part.role === "preview") {
            ctx.beginPath()
            for (let dx = -h-rim; dx < w; dx += 9) {
                ctx.moveTo(x + dx, bottom + rim)
                ctx.lineTo(x + dx + bottom - top + rim, top)
            }
            ctx.strokeStyle = Qt.alpha(tint, .32)
            ctx.lineWidth = .8
            ctx.stroke()
        }
        ctx.restore()
        lip(ctx, x, w, top, rim)
        if (!free && !protectedArea && theme.glow > 0) {
            ctx.strokeStyle = Qt.alpha(tint, .3 * theme.glow)
            ctx.lineWidth = 4
            ctx.stroke()
        }
        ctx.strokeStyle = blend(tint, theme.text, .30)
        ctx.lineWidth = 1
        ctx.stroke()

        if (!gauge.labels || gauge.bar || bottom - top < 20) continue
        const mid = (top + bottom) / 2 + rim
        const label = gauge.vault.formatMemory(part.size)
        const hasName = bottom - top >= 34 && (free || protectedArea)
        const ink = theme.light ? theme.text : "#f5f8fb"
        ctx.textAlign = "center"; ctx.textBaseline = "middle"; ctx.fillStyle = ink
        if (hasName) {
            ctx.font = "11px sans-serif"
            ctx.fillText(free ? "Available" : "Protected", x + w / 2, mid - 8)
        }
        ctx.font = "bold 13px sans-serif"
        ctx.fillText(label, x + w / 2, mid + (hasName ? 7 : 0))
    }
    const outline = gauge.short ? theme.red : theme.muted
    ctx.strokeStyle = Qt.alpha(outline, gauge.short ? .98 : .62)
    ctx.lineWidth = gauge.short ? 2 : 1
    if (rim) {
        lip(ctx,x,w,y+h,rim); ctx.stroke()
        ctx.beginPath()
        ctx.moveTo(x,y); ctx.lineTo(x,y+h); ctx.moveTo(x+w,y); ctx.lineTo(x+w,y+h); ctx.stroke()
        const topGlass = ctx.createLinearGradient(0, y-rim, 0, y+rim)
        topGlass.addColorStop(0, theme.light ? "#e1e8ea" : "#3c4858")
        topGlass.addColorStop(.75, theme.light ? "#f2f6fa" : "#202e3c")
        topGlass.addColorStop(1, theme.light ? "#c3d0db" : "#3c4d61")
        ctx.beginPath(); ctx.ellipse(x, y-rim, w, rim*2)
        ctx.fillStyle = topGlass; ctx.fill()
        ctx.strokeStyle = Qt.alpha(outline, .92); ctx.stroke()
    } else {
        ctx.strokeRect(x+.5, y+.5, w-1, h-1)
    }
    if (gauge.compact || !gauge.total || !gauge.labels) return
    const totalGB = Format.gigabytesFromMib(gauge.total)
    const step = Plot.scale(totalGB, 3).step
    const ticks = [0]
    for (let v = step; v < totalGB - step * .4; v += step) ticks.push(v)
    ticks.push(totalGB)
    ctx.font = "10px sans-serif"; ctx.textAlign = "right"; ctx.textBaseline = "middle"
    ctx.fillStyle = theme.muted
    for (const v of ticks) {
        const label = Format.formatGigabytes(v)
        if (ctx.measureText(label).width + 7 > x) continue
        const at = y + h * (1 - v / totalGB)
        ctx.fillText(label, x-7, at)
        ctx.fillRect(x-5,at,3,1)
    }
}
