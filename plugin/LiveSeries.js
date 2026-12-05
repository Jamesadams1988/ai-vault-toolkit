.pragma library
.import "ModelFormat.js" as Format

// Each filled band is one reported allocation. Missing sensor readings leave a gap.
function read(sample, line, memory) {
    const v = line.field === "total" || line.field === "budget" ? sample[line.field] : (sample[line.field] || {})[line.id]
    if (memory) return Format.gigabytesFromMib(v)
    return typeof v === "number" && Number.isFinite(v) && v >= 0 ? v : null
}

function build(samples, lines, memory) {
    const tracks = lines.map(line => ({line:line, runs:[], latest:null}))
    let peak=0
    for (let i=0;i<samples.length;i++) {
        const sample = samples[i]
        let stack=0
        for (const track of tracks) {
            const v=read(sample, track.line, memory)
            track.latest=v
            if (v===null) continue
            const stacked = memory && track.line.field==="observed"
            const base = stacked ? stack : 0
            const high = base+v
            if (stacked) stack=high
            peak=Math.max(peak, high)
            let run=track.runs[track.runs.length-1]
            const prev=run && run[run.length-1]
            if (!prev || prev.index!==i-1 || sample.time-prev.time>12000) {
                run=[]; track.runs.push(run)
            }
            run.push({time:sample.time,index:i,low:base,high:high})
        }
    }
    return {tracks:tracks,peak:peak,valid:tracks.some(r=>r.runs.length>0)}
}

function scale(peak, target) {
    if (peak<=0) return {step:1,top:4}
    const raw=peak/target, unit=Math.pow(10, Math.floor(Math.log10(raw)))
    const step=([1,2,2.5,5,10].find(n=>n*unit>=raw) || 10)*unit
    return {step:step,top:Math.ceil(peak*1.015/step)*step}
}
