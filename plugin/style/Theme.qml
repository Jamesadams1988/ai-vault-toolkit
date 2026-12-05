pragma Singleton
import QtQuick
import QtCore

QtObject {
    id: root
    readonly property var defaults: ({
            theme: "dark",
            accent: "amber",
            display: "cylinder",
            colors: {
                "qwen35-9b": 0,
                "qwen35-4b": 1,
                "chatterbox": 2
            },
            glow: 0.6,
            motion: true,
            density: "comfortable",
            labels: true,
            widgets: ["memory", "speed", "instances", "events"]
        })
    property Settings storage: Settings {
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/ai-vault-appearance.ini"
        property string preferences: "{}"
    }
    readonly property var prefs: {
        try {
            const saved = Object.assign({}, defaults, JSON.parse(storage.preferences));
            if (saved.display === "pillar") saved.display = "cylinder";
            return saved;
        } catch (e) {
            return Object.assign({}, defaults);
        }
    }
    function setPreference(key, value) {
        const changed = Object.assign({}, prefs);
        changed[key] = value;
        storage.preferences = JSON.stringify(changed);
        storage.sync();
    }
    function reset() {
        storage.preferences = "{}";
        storage.sync();
    }
    readonly property bool light: prefs.theme === "light" || (prefs.theme === "system" && Qt.styleHints.colorScheme === Qt.ColorScheme.Light)
    readonly property string fontFamily: {
        const installed = Qt.fontFamilies()
        for (const family of ["Noto Sans", "Inter", "Adwaita Sans"])
            if (installed.includes(family)) return family
        return "sans-serif"
    }
    readonly property color bg: light ? "#eef1f6" : "#090d13"
    readonly property color panel: light ? "#ffffff" : "#11171e"
    readonly property color raised: light ? "#f0f3f9" : "#1b222b"
    readonly property color line: light ? "#c4cdd9" : "#4b5562"
    readonly property color text: light ? "#162132" : "#f3f1ec"
    readonly property color muted: light ? "#526177" : "#b4bac3"
    readonly property color cyan: light ? "#007982" : "#20e3e2"
    readonly property color violet: light ? "#793fbd" : "#c171ff"
    readonly property color amber: light ? "#9b6005" : "#ffca4b"
    readonly property color red: light ? "#b92e46" : "#ff646c"
    readonly property color accent: prefs.accent === "violet" ? violet : prefs.accent === "cyan" ? cyan : amber
    readonly property bool motion: prefs.motion
    readonly property bool compact: prefs.density === "compact"
    readonly property real glow: Math.max(0, Math.min(1, prefs.glow))
    readonly property var swatches: [violet, cyan, amber, light ? "#3563ae" : "#84aaff", light ? "#387843" : "#8bd8a2", light ? "#ad428b" : "#f194c7"]
    function modelColor(id) {
        if (!id)
            return muted;
        const override = prefs.colors[id];
        if (override !== undefined && swatches[override] !== undefined)
            return swatches[override];
        let hash = 0;
        for (const c of String(id))
            hash = ((hash * 31) + c.charCodeAt(0)) >>> 0;
        return swatches[hash % swatches.length];
    }
}
