import QtQuick

// One optical treatment for cards, controls and medallions. The rim is painted
// past the item's edge so a selected control can cast light onto its neighbors.
Item {
    id: plate
    property color tint: Theme.line
    property bool neutral: Qt.colorEqual(tint, Theme.line)
    property real emphasis: neutral ? 0.5 : 0.85
    property real radius: 8
    property bool inset: false
    property bool halo: true
    readonly property int bleed: halo && !neutral ? 7 : 2

    Canvas {
        id: paint
        anchors.fill: parent
        anchors.margins: -plate.bleed
        property var appearance: [plate.tint, plate.neutral, plate.radius, plate.emphasis,
                                  plate.inset, plate.halo, Theme.glow, Theme.light]
        onAppearanceChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const c = getContext("2d")
            c.reset()
            const b = plate.bleed + 0.6, w = width - 2*b, h = height - 2*b
            if (w < 1 || h < 1) return
            const r = Math.min(plate.radius, w/2, h/2)
            const light = Theme.light
            const tinted = !plate.neutral
            const strength = Math.max(0,Math.min(1,plate.emphasis))
            const glow = Theme.glow * strength
            const ink = plate.tint
            function alpha(col,a) { return Qt.alpha(col,a).toString() }
            function mix(base,col,a) { return Qt.tint(base,Qt.alpha(col,a)).toString() }
            function path(inset) {
                const x=b+inset,y=b+inset, rw=w-2*inset,rh=h-2*inset
                const rr=Math.max(0,Math.min(r-inset,rw/2,rh/2))
                c.beginPath()
                c.moveTo(x+rr,y); c.lineTo(x+rw-rr,y); c.quadraticCurveTo(x+rw,y,x+rw,y+rr)
                c.lineTo(x+rw,y+rh-rr); c.quadraticCurveTo(x+rw,y+rh,x+rw-rr,y+rh)
                c.lineTo(x+rr,y+rh); c.quadraticCurveTo(x,y+rh,x,y+rh-rr)
                c.lineTo(x,y+rr); c.quadraticCurveTo(x,y,x+rr,y); c.closePath()
            }
            path(0)
            if(tinted && plate.halo && glow>0){
                for(const band of [[12,0.024],[8,0.045],[5,0.075],[3,0.12]]){
                    c.strokeStyle=alpha(ink,band[1]*glow); c.lineWidth=band[0]; c.stroke()
                }
            }
            const top=light?"#ffffff":plate.inset?"#10151b":"#202831"
            const body=light?"#f3f5f9":plate.inset?"#090e13":"#10161d"
            const bottom=light?"#e5e9f0":plate.inset?"#10161e":"#0b1016"
            const g=c.createLinearGradient(0,b,0,b+h)
            g.addColorStop(0,tinted?mix(top,ink,(light?0.10:0.22)*strength):top)
            g.addColorStop(Math.min(0.4,11/h),tinted?mix(body,ink,(light?0.05:0.13)*strength):body)
            g.addColorStop(0.72,tinted?mix(bottom,ink,(light?0.035:0.065)*strength):bottom)
            g.addColorStop(1,tinted?mix(body,ink,0.18*strength):body)
            c.fillStyle=g;c.fill()
            if(tinted && glow>0) {
                c.save();c.clip()
                const shine=c.createLinearGradient(0,b,0,b+Math.min(24,h/2))
                shine.addColorStop(0,alpha(ink,(light?.07:.19)*glow));shine.addColorStop(1,alpha(ink,0))
                c.fillStyle=shine;c.fillRect(b,b,w,Math.min(24,h/2))
                c.lineWidth=7;c.strokeStyle=alpha(ink,.065*glow);c.stroke();c.restore()
            }
            const rim=c.createLinearGradient(b,b,b+w*.22,b+h)
            rim.addColorStop(0,tinted?mix(ink,light?"#293849":"#ffffff",light?.18:.23):light?"#a8b6c4":"#73818f")
            rim.addColorStop(0.52,tinted?mix(Theme.line,ink,.45+.40*strength):light?"#b8c0c9":"#404853")
            rim.addColorStop(1,tinted?mix(Theme.line,ink,.55+.33*strength):light?"#a9b5c1":"#56616e")
            c.lineWidth=tinted && strength>.75?1.35:1;c.strokeStyle=rim;c.stroke()
            if (w>12 && h>12) {
                path(1.4); c.lineWidth=.8;c.strokeStyle=light?"#40ffffff":alpha(tinted?ink:"#b6c3cd",tinted?.10*strength:.055);c.stroke()
            }
        }
    }
}
