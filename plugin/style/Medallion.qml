import QtQuick

Canvas {
    id: rim
    required property color tint
    property color paper: Theme.text
    property real glow: Theme.glow
    readonly property bool light: Theme.light
    anchors.margins: -5
    onTintChanged: requestPaint()
    onGlowChanged: requestPaint()
    onLightChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const c = getContext("2d")
        c.reset()
        const r = Math.min(width,height)/2-6
        if(r<=0) return
        const x=width/2,y=height/2
        function alpha(col,a) { return Qt.alpha(col,a).toString() }
        function mix(col,amount) {return Qt.tint(light ? "#fafbff" : "#090b11",Qt.alpha(col,amount)).toString()}
        function ring(rad) { c.beginPath();c.arc(x,y,rad,0,Math.PI*2);c.closePath() }
        const aura=c.createRadialGradient(x,y,r*.9,x,y,r+5)
        aura.addColorStop(0,alpha(tint,0));aura.addColorStop(.42,alpha(tint,.44*glow));aura.addColorStop(1,alpha(tint,0))
        ring(r+5);c.fillStyle=aura;c.fill()
        const fill=c.createLinearGradient(0,y-r,0,y+r)
        fill.addColorStop(0,mix(tint,.72));fill.addColorStop(.23,mix(tint,.31));fill.addColorStop(.67,mix(tint,.13));fill.addColorStop(1,mix(tint,.39))
        ring(r);c.fillStyle=fill;c.fill()
        c.lineWidth=Math.max(1.4,r*.085);const metal=c.createLinearGradient(x-r,y-r,x+r,y+r)
        metal.addColorStop(0,alpha(tint,1));metal.addColorStop(.23,Qt.lighter(tint,1.45).toString());metal.addColorStop(.6,tint.toString());metal.addColorStop(1,Qt.darker(tint,1.35).toString())
        c.strokeStyle=metal;c.stroke()
        ring(r-2);c.lineWidth=1;c.strokeStyle=alpha(tint,.48);c.stroke()
    }
}
