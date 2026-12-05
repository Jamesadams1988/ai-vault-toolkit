import QtQuick
import QtQuick.Layouts
import Quickshell
import "style"
import qs.Ui
import qs.Commons as Commons

BarWidget {
    id: root
    moduleName: "local.ai-vault"
    implicitWidth: icon.implicitWidth
    implicitHeight: icon.implicitHeight
    readonly property string controller: setting("controller", Quickshell.env("AI_VAULT_COMMAND") || "ai-vault")
    readonly property bool popoutSwitchClosing: false
    property bool opened: false
    property bool dashboardRequested: false
    property string page: "capacity"
    property bool compactPanel: false
    readonly property var appearance: Theme.prefs
    readonly property var history: liveHistory
    property string previewId: ""
    property string previewEngine: ""
    property string previewProfile: ""
    property var previewData: ({})
    readonly property bool previewBusy: fitJob.busy
    property var lastOptimization: ({})
    property string optimizeAfterAttach: ""
    readonly property bool previewValid: !statusError && !previewBusy && previewId.length > 0 && previewData.state === "fits"
    LiveHistory { id: liveHistory }
    property string source: "catalog"
    property bool larger: false
    property string findText: ""
    property var results: []
    property bool findSubmitted: false
    property string findError: ""
    property var inventory: ({})
    property string statusError: ""
    property var options: ({})
    property string optionsError: ""
    property string selectedId: ""
    property string engineId: ""
    property bool modelDetail: false
    property string addonText: ""
    property var addonResults: []
    property string addonError: ""
    property bool browsed: false
    property string feedback: ""
    property string activity: ""
    readonly property var library: (inventory.models || []).filter(m => m.ready)
    readonly property var selected: library.find(m => m.id === selectedId) || null
    readonly property var availableEngines: (options.engines || []).filter(e => e.available)
    readonly property var engine: availableEngines.find(e => e.id === engineId) || null
    readonly property var runningModels: (inventory.instances || []).filter(i => i.active)
    readonly property bool working: actionJob.busy
    readonly property bool finding: findJob.busy || findDelay.running
    readonly property bool loadingOptions: optionsJob.busy
    readonly property bool loadingStatus: statusJob.busy
    readonly property bool loadingAddons: addonsJob.busy
    Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

    function t(key) { return strings.t(key) }
    function size(bytes) {
        if (typeof bytes !== "number" || bytes <= 0) return ""
        if (bytes < 1000000) return Commons.I18n.formatNumber(bytes / 1000, 1) + " kB"
        if (bytes < 100000000) return Commons.I18n.formatNumber(bytes / 1000000, 1) + " MB"
        return Commons.I18n.formatNumber(bytes / 1000000000, bytes % 1000000000 ? 1 : 0) + " GB"
    }
    function kind(id) { return id ? strings.t("kind." + id, id) : "" }
    function gib(mib) {
        return typeof mib === "number" && Number.isFinite(mib)
            ? Commons.I18n.formatNumber(mib / 1024, mib > 0 && mib < 100 ? 2 : (mib % 1024 ? 1 : 0)) + " GiB"
            : "Unmeasured"
    }
    function modelColor(id) { return Theme.modelColor(id) }
    function poolTitle() {
        const pool = (inventory.capacity || {}).pool
        return pool === "shared" ? "Shared" : pool === "host" ? "System" : pool === "gpu" ? "GPU" : "Device"
    }
    function previewModel(id, engine, profile) {
        if (!id) return
        const previous = previewId === id && previewEngine === (engine || "auto") && previewProfile === (profile || "")
        previewId = id
        previewEngine = engine || "auto"
        previewProfile = profile || ""
        if (!previous) previewData = {}
        page = "capacity"
        compactPanel = false
        queryPreview()
    }
    function queryPreview() {
        if (!previewId) return
        const args = ["preview", previewId, "--engine", previewEngine]
        if (previewProfile) args.push("--profile", previewProfile)
        fitJob.request(args)
    }
    function clearPreview() { previewId = ""; previewEngine = ""; previewProfile = ""; previewData = {} }
    function loadPreview() {
        if (working || !previewValid) return
        const args = ["load", previewId, "--engine", previewData.engine || previewEngine]
        const profile = previewData.profile || previewProfile
        if (typeof profile === "string" && profile) args.push("--profile",profile)
        act(args, "Loading model…")
    }
    function attachAndOptimize(model, adapter) {
        if (working) return
        optimizeAfterAttach = model
        act(["use-adapter",model,adapter],"Attaching adapter…")
    }
    function open() {
        dashboardRequested = true
        opened = true
        refresh()
        if (page === "find" && source === "catalog") search()
        if (selectedId) loadOptions()
    }
    function close() { opened = false; liveHistory.previous = null }
    function toggle() { if (opened) close(); else open() }
    function closeForPopoutSwitch() { close() }
    function refresh() { if (!statusJob.busy) statusJob.request(opened ? ["dashboard", "--usage"] : ["dashboard"]) }
    function search() {
        findDelay.stop()
        findSubmitted = true
        findError = ""
        let args = ["find", "--source", source]
        if (larger) args.push("--larger")
        if (findText.trim()) args.push("--", findText.trim())
        findJob.request(args)
    }
    function editFind(text) {
        findText = text
        findSubmitted = false
        results = []
        findError = ""
        if (source === "catalog") findDelay.restart()
    }
    function selectSource(value) {
        if (value === source) return
        source = value
        results = []
        search()
    }
    function findStrata() {
        findText = "Strata"
        source = "hub"
        larger = true
        results = []
        search()
    }
    function go(destination) {
        page = destination
        compactPanel = false
        if (destination !== "capacity") clearPreview()
        if (destination === "library") modelDetail = false
        if (destination === "addons" && !selectedId && library.length) chooseModel(library[0].id)
        if (destination === "find" && source === "catalog") search()
    }
    function chooseModel(id) {
        if (selectedId !== id) {
            options = {}
            engineId = ""
            addonResults = []
            addonError = ""
            browsed = false
            addonText = ""
        }
        selectedId = id
        loadOptions()
    }
    function manage(id) {
        clearPreview()
        compactPanel = false
        chooseModel(id)
        page = "library"
        modelDetail = true
    }
    function loadOptions() {
        optionsError = ""
        if (selectedId) optionsJob.request(["options", selectedId])
    }
    function browseAddons() {
        if (!selected || !options.adapters_supported) return
        browsed = true
        addonError = ""
        addonResults = []
        let args = ["adapters", selectedId]
        if (addonText.trim()) args.push("--", addonText.trim())
        addonsJob.request(args)
    }
    function assetArgs(item) { return ["--repo", item.repo, "--file", item.file, "--revision", item.revision] }
    function act(args, progress) {
        if (working) return
        feedback = ""
        activity = progress
        actionJob.request(args)
    }
    function download(row) {
        const args = row.source === "hub" || source === "hub" ? assetArgs(row) : [row.id]
        act(["download"].concat(args), t("downloading").arg(row.name))
    }

    Timer { id: findDelay; interval: 250; onTriggered: root.search() }
    Timer { interval: root.opened ? 3000 : 30000; repeat: true; running: true; onTriggered: root.refresh() }
    Component.onCompleted: Qt.callLater(refresh)
    VaultRequest {
        id: statusJob
        controller: root.controller
        failureText: root.t("controllerError")
        onFinished: (data, error) => {
            root.statusError = error
            if (error) return
            root.inventory = data
            if (root.opened && job.command.includes("--usage")) liveHistory.record(data)
            if (root.opened && root.page === "capacity" && root.previewId && !root.working && !fitJob.busy) root.queryPreview()
            if (root.selectedId && !root.selected) {
                root.selectedId = ""
                root.options = {}
                root.modelDetail = false
                root.addonResults = []
                root.browsed = false
            }
            if (root.page === "addons" && !root.selectedId && root.library.length) root.chooseModel(root.library[0].id)
        }
    }
    VaultRequest {
        id: fitJob
        controller: root.controller
        failureText: "Fit check unavailable"
        onFinished: (data,error) => {
            const cmd = job.command
            if (cmd[4] !== root.previewId || cmd[6] !== root.previewEngine || (cmd[8] || "") !== root.previewProfile) return
            root.previewData = error ? {state:"unknown",reason:error} : data
        }
    }
    VaultRequest {
        id: findJob
        controller: root.controller
        failureText: root.t("findError")
        property string submittedText: commandQuery(job.command)
        function commandQuery(argv) { const i = argv.indexOf("--", 3); return i < 0 ? "" : argv[i + 1] }
        onFinished: (data, error) => {
            if (submittedText !== root.findText.trim()) return
            root.findError = error
            root.results = error ? [] : (data.results || [])
        }
    }
    VaultRequest {
        id: optionsJob
        controller: root.controller
        failureText: root.t("optionsError")
        onFinished: (data, error) => {
            if (job.command[4] !== root.selectedId) return
            root.optionsError = error
            root.options = error ? {} : data
            if (!root.engine) root.engineId = data.recommended || (root.availableEngines.length ? root.availableEngines[0].id : "")
        }
    }
    VaultRequest {
        id: addonsJob
        controller: root.controller
        failureText: root.t("addonsError")
        onFinished: (data, error) => {
            if (!root.browsed || job.command[4] !== root.selectedId) return
            root.addonError = error
            root.addonResults = error ? [] : (data.results || []).filter(row => row.compatible !== false && row.downloadable !== false)
        }
    }
    VaultRequest {
        id: actionJob
        controller: root.controller
        failureText: root.t("actionError")
        onFinished: (data, error) => {
            root.activity = ""
            const message = error || data.message || root.t("done")
            root.feedback = data.path && !message.includes(data.path) ? message + "\n" + data.path : message
            const command = job.command[3]
            if (command === "optimize") root.lastOptimization = Object.assign({},data,{model:job.command[4],engine:job.command[6],failure:error})
            if (!error && command === "load") root.clearPreview()
            statusJob.request(root.opened ? ["dashboard","--usage"] : ["dashboard"])
            if (command === "use-adapter" && root.optimizeAfterAttach) {
                const model = root.optimizeAfterAttach
                root.optimizeAfterAttach = ""
                if (!error) root.act(["optimize",model,"--engine","llama"],"Optimizing the combined model and adapter…")
            }
            if (root.selectedId && job.command[3] !== "download") root.loadOptions()
            if (!error && job.command[3] === "download" && root.page === "find") root.search()
        }
    }
    WidgetButton {
        id: icon
        anchors.fill:parent
        bar:root.bar
        text:root.vertical ? "AV" : root.runningModels.length ? "AV  ● "+root.runningModels.length : "AV"
        tooltipText:"AI Vault  ·  "+root.runningModels.length+" running  ·  "+root.gib((root.inventory.capacity || {}).available_mib)+" available"
        onPressed:root.toggle()
    }
    KeyboardPanel {
        id:panel
        anchorItem:icon;bar:root.bar;owner:root;open:root.opened
        contentWidth: Math.min(root.compactPanel ? 410 : 1280, (screen ? screen.width : 1140)-24)
        contentHeight: Math.min(root.compactPanel ? 340 : (contentWidth < 1160 ? 835 : 720), (screen ? screen.height : 850)-root.barSize-34)
        borderSpec: Commons.Border.none()
        padding:0
        Loader {
            anchors.fill:parent
            active:root.dashboardRequested
            sourceComponent:Dashboard { vault:root }
        }
    }
}
