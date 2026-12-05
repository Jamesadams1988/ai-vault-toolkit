.pragma library
.import "ModelFormat.js" as Format
.import "LiveSeries.js" as Plot

function rgba(color, a) { return Qt.alpha(color, Math.max(0, Math.min(1, a))).toString() }
function mix(base, color, a) { return Qt.tint(base, Qt.alpha(color, a)).toString() }

function pathBand(c,x,w,top,bottom,rim) {
    c.beginPath()
    c.moveTo(x,top)
    c.bezierCurveTo(x+w*0.12,top+rim, x+w*0.88,top+rim, x+w,top)
    c.lineTo(x+w,bottom)
    c.bezierCurveTo(x+w*0.88,bottom+rim, x+w*0.12,bottom+rim, x,bottom)
    c.closePath()
}

function lip(c,x,w,y,rim) {
    c.beginPath()
    c.moveTo(x,y)
    c.bezierCurveTo(x+w*0.12,y+rim,x+w*0.88,y+rim,x+w,y)
}

function elide(c,text,width) {
    if (c.measureText(text).width <= width) return text
    let name=text
    while (name.length && c.measureText(name+"…").width > width) name=name.slice(0,-1)
    return name ? name+"…" : ""
}

function text(c, label, x,y, color, px, bold, align) {
    c.font=(bold?"bold ":"")+px+"px sans-serif"
    c.textBaseline="middle"; c.textAlign=align || "center"; c.fillStyle=color
    c.fillText(label,x,y)
}

function hatch(c,x,y,w,h,ink) {
    c.lineWidth=1; c.strokeStyle=ink
    c.beginPath()
    for(let i=-h-6;i<w+6;i+=8){c.moveTo(x+i,y+h);c.lineTo(x+i+h,y)}
    c.stroke()
}

function draw(c, g, s, theme) {
    c.reset()
    const x=s.leftEdge, w=s.vesselWidth, y=s.topEdge, h=s.vesselHeight, rim=s.rimHeight
    if(w<2 || h<2) return
    const bar=g.bar, light=theme.light, glow=theme.glow
    const dark=light ? "#eef3f7" : "#0b1118"
    const ink=theme.text.toString(), muted=theme.muted.toString()
    const center=x+w/2
    const at=amount=>y+h-(g.total>0?amount/g.total:0)*h
    const callouts=[]
    c.fillStyle=dark
    if(bar) c.fillRect(x,y,w,h)
    else {pathBand(c,x,w,y,y+h,rim);c.fill()}

    for(const p of g.parts){
        if(g.total<=0 || p.end<=p.start) continue
        const start=p.start/g.total, length=(p.end-p.start)/g.total
        const sx=bar?x+start*w:x, sy=bar?y:at(p.end)
        const sw=bar?w*length:w, sh=bar?h:h*length
        const active=p.role==="model" || p.role==="preview"
        const reserve=p.role==="reserve"
        const tint=p.tint
        c.save()
        if(bar){c.beginPath();c.rect(sx,sy,sw,sh)}
        else pathBand(c,sx,sw,sy,sy+sh,rim)
        c.clip()
        const fill=c.createLinearGradient(sx,sy,bar?sx:sx+sw,bar?sy+sh:sy)
        if(active){
            const color=Qt.tint("#000000",tint)
            const inkColor=!light && color.hsvSaturation>0.05 ?
                        Qt.hsva(color.hsvHue,Math.min(1,color.hsvSaturation+0.19),color.hsvValue,1) : color
            const tone=light ? "#f0f2fa" : "#050811"
            fill.addColorStop(0,mix(tone,inkColor,light?0.43:0.84))
            fill.addColorStop(0.07,mix(tone,inkColor,light?0.26:0.39))
            fill.addColorStop(0.48,mix(tone,inkColor,light?0.17:0.28))
            fill.addColorStop(0.84,mix(tone,inkColor,light?0.21:0.31))
            fill.addColorStop(1,mix(tone,inkColor,light?0.46:0.80))
        } else {
            const wall=reserve ? "#c1c9d3" : muted
            fill.addColorStop(0,mix(dark,wall,light?0.22:0.24))
            fill.addColorStop(0.12,mix(dark,wall,reserve?0.13:0.05))
            fill.addColorStop(0.6,mix(dark,wall,reserve?0.1:0.02))
            fill.addColorStop(1,mix(dark,wall,reserve?0.24:0.13))
        }
        c.fillStyle=fill;c.fillRect(sx,sy-rim,sw,sh+3*rim)
        if(active) {
            const shine=c.createLinearGradient(0,sy,0,sy+sh+rim)
            shine.addColorStop(0,rgba(tint,0.23+glow*0.20))
            shine.addColorStop(0.21,rgba(tint,0.02))
            shine.addColorStop(0.75,rgba(tint,0.015))
            shine.addColorStop(1,rgba(tint,0.2+glow*0.12))
            c.fillStyle=shine;c.fillRect(sx,sy,sw,sh+rim)
            if(!bar && glow>0) {
                lip(c,sx,sw,sy,rim);c.strokeStyle=rgba(tint,glow*0.13);c.lineWidth=8;c.stroke()
            }
        }
        if(reserve || p.role==="preview")
            hatch(c,sx,sy,sw,sh+rim,rgba(reserve?muted:tint,reserve?0.32:0.56))
        c.restore()
        c.save()
        if(bar) {
            c.strokeStyle=rgba(tint,active?0.94:0.45);c.lineWidth=1
            c.strokeRect(sx+0.5,sy+0.5,Math.max(0,sw-1),Math.max(0,sh-1))
        } else {
            if(active) {
                c.strokeStyle=rgba(tint,0.74+0.22*glow);c.lineWidth=1.25
                c.beginPath();c.moveTo(sx,sy);c.lineTo(sx,sy+sh)
                c.moveTo(sx+sw,sy);c.lineTo(sx+sw,sy+sh);c.stroke()
                lip(c,sx,sw,sy,rim);c.stroke()
            }
        }
        const label=p.role==="preview" ? "Preview · "+g.modelName(p.model) : p.label
        const middle=sy+sh/2+(bar?0:rim*0.67)
        if(g.labels && (bar?sw>(g.compact && !g.richBar?80:42):sh>=17)){
            const value=p.size-(p.end-p.start)>0.01?"Exceeds capacity":g.vault.formatMemory(p.size)
            let name=reserve?"Protected headroom":label
            const oneLine=reserve?"Protected  "+value:p.role==="free"?value+" available":active?value:value+" used"
            const px=w>170?16:13
            c.font="bold "+px+"px sans-serif"
            name=elide(c,name,sw-9)
            if(sh>=23 && (!bar || sw>92) && (active || reserve || (bar && g.richBar))){
                const bandFont=sh<32?Math.min(px,12):px
                text(c,name,sx+sw/2,middle-5.7,ink,bandFont,true)
                text(c,(active && !bar && p.role==="model"?"budget ":"")+value,sx+sw/2,middle+7,ink,bandFont-1,false)
            } else {
                c.font="bold "+px+"px sans-serif"
                text(c,elide(c,oneLine,sw-6),sx+sw/2,middle,ink,px,true)
            }
        }
        if(!bar && s.calloutWidth && p.model && p.role==="model")
            callouts.push({middle:middle,name:label,tint:tint,value:g.vault.formatMemory(p.size)})
        c.restore()
    }
    if(bar){
        c.strokeStyle=rgba(g.blocked?theme.red:muted,g.blocked?1:0.62)
        c.lineWidth=g.blocked?2:1;c.strokeRect(x+0.5,y+0.5,w-1,h-1)
        return
    }
    // The forward face of each filled layer catches light along the meniscus.
    // Draw these reflections after the neighboring layers so the darker glass cannot cover them.
    for(const p of g.parts) {
        if(p.end<=p.start || (p.role!=="model" && p.role!=="preview")) continue
        const topY=at(p.end), bottomY=at(p.start)
        c.save()
        lip(c,x,w,topY,rim)
        if(glow>0) {
            c.strokeStyle=rgba(p.tint,0.10*glow);c.lineWidth=10;c.stroke()
            c.strokeStyle=rgba(p.tint,0.27*glow);c.lineWidth=5;c.stroke()
        }
        c.strokeStyle=mix(p.tint,light?"#4a5868":"#ffffff",0.23);c.lineWidth=1.55;c.stroke()
        for (const side of [x,x+w]) {
            c.strokeStyle=rgba(p.tint,0.32*glow);c.lineWidth=3;c.beginPath();c.moveTo(side,topY);c.lineTo(side,bottomY);c.stroke()
        }
        c.restore()
    }
    const top=c.createLinearGradient(0,y-rim,0,y+rim)
    top.addColorStop(0,light?"#d8dfeb":"#4a5666")
    top.addColorStop(0.80,light?"#eef2f7":"#222a36")
    top.addColorStop(1,light?"#c3ccd8":"#515967")
    c.beginPath();c.ellipse(x,y-rim,w,2*rim);c.fillStyle=top;c.fill()
    c.strokeStyle=rgba(g.blocked?theme.red:theme.text,light?0.5:0.82);c.lineWidth=1;c.stroke()
    const base=g.parts.find(p=>p.start===0 && p.end>0)
    const baseTint=base && base.role==="model"?base.tint:muted
    c.beginPath();c.ellipse(x,y+h-rim,w,2*rim)
    c.fillStyle=rgba(baseTint,0.15+glow*0.13);c.fill()
    c.strokeStyle=rgba(baseTint,0.81);c.lineWidth=1.3;c.stroke()
    if (g.total && s.axisWidth>0){
        const ax=x-10
        c.strokeStyle=rgba(ink,0.65);c.lineWidth=1;c.beginPath();c.moveTo(ax,y);c.lineTo(ax,y+h);c.stroke()
        const totalGB=Format.gigabytesFromMib(g.total)
        const step=Plot.scale(totalGB,3).step
        const ticks=[0]
        // Leave room for the exact device capacity at the rim.
        for(let gb=step;gb<totalGB-step*0.35;gb+=step)ticks.push(gb)
        ticks.push(totalGB)
        for(const v of ticks){
            const ty=y+h*(1-v/totalGB);c.beginPath();c.moveTo(ax-3,ty);c.lineTo(ax+5,ty);c.stroke()
            text(c,Format.formatGigabytes(v),ax-7,ty,ink,s.axisWidth>56?12:10,false,"right")
        }
        if(g.modelLimit>0 && g.modelLimit<g.total && g.labels && w>=115){
            const ty=at(g.modelLimit)+rim*0.65
            c.strokeStyle=rgba(ink,0.76);c.lineWidth=1;c.setLineDash([4,3])
            c.beginPath();c.moveTo(x+1,ty);c.lineTo(x+w-1,ty);c.stroke();c.setLineDash([])
            if(h*(g.total-g.modelLimit)/g.total>43){
                const caption=g.vault.formatMemory(g.modelLimit)+" model limit"
                c.font="11px sans-serif"
                const span=c.measureText(caption).width
                c.fillStyle=dark;c.fillRect(center-span/2-3,ty-6,span+6,12)
                text(c,caption,center,ty,ink,11,false)
            }
        }
    }
    if(g.labels && s.calloutWidth && callouts.length){
        const ordered=callouts.reverse()
        c.font="bold 12px sans-serif"
        const widthForName=s.width-(x+w+17)-1
        const wraps=ordered.some(p=>p.name.includes(" ") && c.measureText(p.name).width>widthForName)
        const separation=wraps?43:31
        const count=Math.min(ordered.length,Math.max(0,Math.floor(h/separation)))
        let last=y + separation/2 - separation
        for(let i=0;i<count;i++){
            const t=ordered[i]
            const latest=y+h-(count-i-0.5)*separation
            const pos=Math.min(latest,Math.max(last+separation,t.middle-4))
            last=pos
            const lineX=x+w, labelX=lineX+17
            c.strokeStyle=t.tint;c.lineWidth=1.4;c.beginPath();c.moveTo(lineX,t.middle);c.lineTo(lineX+10,pos);c.lineTo(labelX-3,pos);c.stroke()
            c.fillStyle=t.tint;c.beginPath();c.arc(lineX,t.middle,2.6,0,Math.PI*2);c.fill()
            const room=s.width-labelX-1
            c.font="bold 12px sans-serif"
            const words=t.name.split(" ")
            if(words.length>1 && c.measureText(t.name).width>room){
                const first=words.shift()
                text(c,elide(c,first,room),labelX,pos-12,ink,12,true,"left")
                text(c,elide(c,words.join(" "),room),labelX,pos,ink,12,true,"left")
                text(c,t.value+" budget",labelX,pos+12,muted,11,false,"left")
            }else {
                text(c,elide(c,t.name,room),labelX,pos-4,ink,12,true,"left")
                text(c,t.value+" budget",labelX,pos+9,muted,11,false,"left")
            }
        }
    }
    if(g.blocked){
        c.strokeStyle=rgba(theme.red,0.26*glow);c.lineWidth=6;pathBand(c,x,w,y,y+h,rim);c.stroke()
        c.strokeStyle=theme.red.toString();c.lineWidth=1.5;pathBand(c,x,w,y,y+h,rim);c.stroke()
    }
}
