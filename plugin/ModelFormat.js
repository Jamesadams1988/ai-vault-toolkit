.pragma library

function badge(name, kind) {
    if (kind === "speech") return "TTS"
    const tokens = String(name || "").match(/^(\w).*?\b(\d+(?:\.\d+)?)\s*[Bb]\b/)
    if (tokens) return tokens[1].toUpperCase() + tokens[2]
    return ({text: "TX", image: "IM", video: "VD", audio: "AU", "computer-use": "CU"})[kind] || "AI"
}

function baseLabel(file) {
    return String(file || "").split("/").pop()
}

function number(value, unit, decimals) {
    return typeof value === "number" && isFinite(value) ? value.toLocaleString(Qt.locale(), "f", decimals) + " " + unit : "Unmeasured"
}

function gigabytesFromMib(mib) {
    return typeof mib === "number" && Number.isFinite(mib) && mib >= 0
        ? mib * 1048576 / 1e9 : null
}

function formatGigabytes(gb) {
    if (typeof gb !== "number" || !Number.isFinite(gb) || gb < 0) return "Unmeasured"
    if (gb > 0 && gb < 0.001) return "<" + number(0.001, "GB", 3)
    const decimals = Number.isInteger(gb) ? 0 : gb < 0.01 ? 3 : gb < 0.1 ? 2 : 1
    return number(gb, "GB", decimals)
}

function trialTitle(profile) {
    if (!profile) return "Engine check"
    const parts = []
    if (profile.cpu_only) parts.push("CPU")
    else if (typeof profile.gpu_layers === "number") parts.push(profile.gpu_layers + " GPU layers")
    if (profile.threads) parts.push(profile.threads + " threads")
    if (profile.batch) parts.push("Batch " + profile.batch)
    if (profile.comfy_mode) parts.push(profile.comfy_mode)
    if (profile.strata_backend) parts.push(profile.strata_backend.toUpperCase())
    return parts.join(" · ") || "Engine defaults"
}

function profileTitle(profile) {
    const values = []
    if (profile.cpu_only) values.push("CPU")
    if (profile.context > 0) values.push(profile.context + " context")
    if (profile.sessions > 0) values.push(profile.sessions + (profile.sessions === 1 ? " session" : " sessions"))
    if (profile.cache) values.push(String(profile.cache).toUpperCase() + " cache")
    if (typeof profile.gpu_layers === "number") values.push(profile.gpu_layers + " GPU layers")
    return values.join(" · ") || trialTitle(profile)
}
