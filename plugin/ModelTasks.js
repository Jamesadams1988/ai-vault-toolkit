.pragma library

const choices = [
    ["All tasks", ""],
    ["Text generation", "text-generation"], ["Image + text to text", "image-text-to-text"],
    ["Text to image", "text-to-image"], ["Text to video", "text-to-video"],
    ["Text to speech", "text-to-speech"], ["Text to audio", "text-to-audio"],
    ["Audio to audio", "audio-to-audio"], ["Speech recognition", "automatic-speech-recognition"],
    ["Feature extraction", "feature-extraction"], ["Sentence similarity", "sentence-similarity"],
    ["Summarization", "summarization"], ["Translation", "translation"],
    ["Question answering", "question-answering"], ["Text classification", "text-classification"],
    ["Image to image", "image-to-image"], ["Image to video", "image-to-video"],
    ["Image + text to video", "image-text-to-video"],
    ["Image classification", "image-classification"], ["Image segmentation", "image-segmentation"],
    ["Object detection", "object-detection"], ["Visual question answering", "visual-question-answering"],
    ["Any to any", "any-to-any"]
]

const byKind = {
    text: "text-generation", image: "text-to-image", video: "text-to-video",
    speech: "text-to-speech", audio: "text-to-audio", "computer-use": "image-text-to-text"
}

function taskOf(model) {
    return model.task || model.pipeline_tag || byKind[model.kind] || (model.can_enable ? "text-generation" : "unknown")
}

function label(id) {
    const item = choices.find(c => c[1] === id)
    if (item) return item[0]
    if (id === "unknown") return "Task unclassified"
    if (id === "draft-model") return "Speculative decoding drafts"
    const words = id.replace(/-/g, " ")
    return words.charAt(0).toUpperCase() + words.slice(1)
}

function groups(models) {
    const entries = new Map()
    for (const model of models) {
        const task = taskOf(model)
        if (!entries.has(task)) entries.set(task, [])
        entries.get(task).push(model.id)
    }
    const order = choices.map(c => c[1])
    const rank = id => {
        const known = order.indexOf(id)
        return known >= 0 ? known : order.length + (id === "unknown" ? 1 : 0)
    }
    return Array.from(entries, ([task, ids]) => ({task, ids})).sort((a,b) =>
        rank(a.task) - rank(b.task) || a.task.localeCompare(b.task))
}
