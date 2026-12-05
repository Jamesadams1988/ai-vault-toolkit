import QtQuick
import QtQuick.Layouts
import Quickshell
import "ModelFormat.js" as Format
import "style"
import qs.Ui
import qs.Commons as Commons

BarWidget {
    id: root
    moduleName: "local.ai-vault"
    implicitWidth: icon.implicitWidth
    implicitHeight: icon.implicitHeight
    readonly property string bundledController: decodeURIComponent(Qt.resolvedUrl("../vault/ai-vault").toString().slice("file://".length))
    readonly property string controller: setting("controller", Quickshell.env("AI_VAULT_COMMAND") || bundledController)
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
    property string optimizationId: ""
    property var optimizationRecord: ({})
    property string optimizationOrigin: "library"
    property bool optimizationWasDetail: false
    property var advisor: ({})
    property var desktopDefault: ({})
    property var harnessDirectory: []
    property string harnessError: ""
    function readSettings() { advisorRead.request(["advisor"]); desktopRead.request(["desktop-default"]); catalogRead.request(["harnesses"]) }
    function showLastOptimization() {
        optimizationOrigin = page
        optimizationWasDetail = modelDetail
        page = "optimization"
        optimizationRead.request(["optimization-status", "latest"])
    }
    function goBack() {
        if (page === "optimization") {
            page = optimizationOrigin
            modelDetail = optimizationWasDetail
        } else if (page === "addons") backFromAdapters()
        else go("library")
    }
    property string optimizeAfterAttach: ""
    readonly property bool previewValid: !statusError && !previewBusy && previewId.length > 0 && previewData.state === "fits"
    LiveHistory { id: liveHistory }
    property string source: "hub"
    property var findFilters: ({sort:"downloads"})
    property var adapterBase: ({})
    property string adapterOrigin: "library"
    property string adapterSort: "downloads"
    property bool adapterFromDetail: false
    readonly property bool adapterLocal: !!adapterBase.id && library.some(m => m.id === adapterBase.id)
    property bool larger: false
    property string findText: ""
    property var results: []
    property bool findSubmitted: false
    property int findLimit: 8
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
    readonly property var library: (inventory.models || []).filter(m => m.ready || m.installed)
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
    function formatMemory(mib) {
        return Format.formatGigabytes(Format.gigabytesFromMib(mib))
    }
    function modelColor(id) { return Theme.modelColor(id) }
    function marketedCapacity() {
        const device = (inventory.hardware || {}).device_name || ""
        return /\bRTX 3090$/.test(device) && inventory.capacity?.total_mib === 24576 ? "24 GB" : ""
    }
    function memoryExplanation() {
        const cap = inventory.capacity || {}
        if (typeof cap.total_mib !== "number") return "Capacity has not been reported."
        const rating = marketedCapacity()
        const spec = rating ? "NVIDIA lists this card as " + rating + ". " : ""
        return spec + "The driver reports " + cap.total_mib.toLocaleString(Qt.locale(), "f", 0) + " MiB, equivalent to " + formatMemory(cap.total_mib) + " in decimal units."
    }
    function openAdaptersForModel(id) {
        const model = library.find(m => m.id === id)
        if (model) openAdapters(model, "library")
    }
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
        const row = library.find(m => m.id === previewId)
        if (row && row.ready === false) {
            previewData = {state:"unknown", model:row.id, reason:row.enable_reason || row.library_reason || "Check the local model files before launching."}
            return
        }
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
    function findArgs() {
        const args = ["find", "--source", source, "--fit", larger ? "all" : "gpu"]
        if (larger) args.push("--larger")
        if (source === "hub") {
            args.push("--limit", String(findLimit))
            for (const key of ["task","library","language","license","author","sort"]) {
                if (findFilters[key]) args.push("--"+key, String(findFilters[key]))
            }
        }
        if (findText.trim()) args.push("--", findText.trim())
        return args
    }
    function setFindFilter(key, value) {
        findFilters = Object.assign({},findFilters,{[key]:value})
        search()
    }
    function search(limit) {
        findLimit = limit || 8
        findDelay.stop()
        findSubmitted = true
        findError = ""
        findJob.request(findArgs())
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
        findDelay.stop()
        source = value
        results = []
        findError = ""
        findSubmitted = false
        if (value === "catalog" || findText.trim()) search()
    }
    function findStrata() {
        findFilters = {sort:"downloads"}
        findText = "Strata"
        source = "hub"
        larger = true
        results = []
        search()
    }
    function go(destination) {
        page = destination === "live" ? "capacity" : destination
        if (page === "settings") readSettings()
        compactPanel = false
        if (page !== "capacity") clearPreview()
        if (destination === "library") modelDetail = false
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
    property string detailOrigin: "library"
    property var detailPreview: ({})
    function backFromDetail() {
        modelDetail = false
        if (detailOrigin === "capacity" && detailPreview.id)
            previewModel(detailPreview.id, detailPreview.engine, detailPreview.profile)
        else go(detailOrigin)
    }
    function manage(id) {
        detailOrigin = ["capacity", "library", "live", "find"].includes(page) ? page : "library"
        detailPreview = {id:previewId, engine:previewEngine, profile:previewProfile}
        clearPreview()
        compactPanel = false
        chooseModel(id)
        page = "library"
        modelDetail = true
    }
    function loadOptions() {
        optionsError = ""
        if (selected?.kind === "local") { options = {}; engineId = ""; return }
        if (selectedId) optionsJob.request(["options", selectedId])
    }
    function enableLocal(id) {
        const row = library.find(m => m.id === id)
        if (!working && row?.can_enable) act(["storage","enable",id],"Verifying the local model file…")
    }
    function openAdapters(row, origin) {
        if (!row) return
        adapterOrigin = origin || "library"
        adapterFromDetail = modelDetail && adapterOrigin === "library"
        adapterBase = row
        adapterSort = "downloads"
        if (adapterLocal) chooseModel(row.id)
        addonResults = []
        addonError = ""
        addonText = ""
        browsed = false
        go("addons")
        if (adapterLocal || (row.repo && row.revision)) browseAddons()
    }
    function backFromAdapters() {
        go(adapterOrigin)
        if (adapterFromDetail && adapterLocal) { chooseModel(adapterBase.id); modelDetail = true }
    }
    function adapterArgs() {
        const args = ["adapters"]
        if (adapterLocal) args.push(adapterBase.id)
        else if (adapterBase.repo && adapterBase.revision) args.push("--repo",adapterBase.repo,"--revision",adapterBase.revision)
        else return []
        args.push("--sort",adapterSort)
        if (addonText.trim()) args.push("--term", addonText.trim())
        return args
    }
    function browseAddons() {
        const args = adapterArgs()
        if (!args.length) return
        browsed = true
        addonError = ""
        addonResults = []
        addonsJob.request(args)
    }
    function assetArgs(item) { return ["--repo", item.repo, "--file", item.file, "--revision", item.revision] }
    function act(args, progress) {
        if (working) return
        feedback = ""
        if (args[0] === "optimize") {
            function arg(key, fallback) { const i = args.indexOf(key); return i >= 0 ? args[i+1] : fallback }
            optimizationOrigin = page
            optimizationWasDetail = modelDetail
            optimizationId = ""
            optimizationRecord = {status:"planning", model:args[1], engine:arg("--engine","auto"),
                                  context:Number(arg("--context",2048)), sessions:Number(arg("--sessions",1))}
            page = "optimization"
            compactPanel = false
            activity = ""
            return
        }
        activity = progress
        actionJob.request(args)
    }
    function startOptimization(model, engineName, context, sessions, candidateIds) {
        if (working || !candidateIds || !candidateIds.length) return
        optimizationId = "run-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2,10)
        optimizationRecord = {model:model, engine:engineName, context:context, sessions:sessions, status:"starting", events:[]}
        const args = ["track-optimize",model,"--engine",engineName,"--context",String(context),
                      "--sessions",String(sessions),"--run-id",optimizationId]
        for (const id of candidateIds) args.push("--candidate",id)
        actionJob.request(args)
    }
    function download(row) {
        const args = row.source === "hub" ? assetArgs(row) : [row.id]
        act(["download"].concat(args), t("downloading").arg(row.name))
    }

    Timer {
        interval: 650; repeat: true
        running: root.opened && !!root.optimizationId && (root.working || ["running","starting"].includes(root.optimizationRecord.status))
        onTriggered: if (!optimizationRead.busy) optimizationRead.request(["optimization-status", root.optimizationId])
    }
    VaultRequest {
        id: optimizationRead; controller: root.controller; failureText: "Progress unavailable"
        onFinished: (data, error) => {
            if (data.id && (data.id === root.optimizationId || job.command[4] === "latest")) {
                root.optimizationId = data.id
                root.optimizationRecord = data
                if (data.result) root.lastOptimization = Object.assign({}, data.result, {model:data.model, engine:data.engine})
            } else if (error && !root.working) root.feedback = error
        }
    }
    VaultRequest {
        id: desktopRead; controller: root.controller; failureText: "Desktop default unavailable"
        onFinished: (data,error) => root.desktopDefault = error ? {reason:error} : data
    }
    VaultRequest {
        id: advisorRead; controller: root.controller; failureText: "Advisor settings unavailable"
        onFinished: (data, error) => { if (!error) root.advisor = data }
    }
    VaultRequest {
        id: catalogRead; controller: root.controller; failureText: "Harness directory unavailable"
        onFinished: (data, error) => { root.harnessError = error; root.harnessDirectory = data.harnesses || [] }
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
            const wasExternal = root.selected?.kind === "local"
            root.inventory = data
            if (wasExternal && root.selected && root.selected.kind !== "local") root.loadOptions()
            if (root.opened && job.command.includes("--usage")) liveHistory.record(data)
            if (root.opened && root.page === "capacity" && root.previewId && !root.working && !fitJob.busy) root.queryPreview()
            if (root.selectedId && !root.selected) {
                root.selectedId = ""
                root.options = {}
                root.modelDetail = false
                root.addonResults = []
                root.browsed = false
            }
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
        onFinished: (data, error) => {
            if (!root.findSubmitted || JSON.stringify(job.command.slice(3)) !== JSON.stringify(root.findArgs())) return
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
            if (!root.browsed || JSON.stringify(job.command.slice(3)) !== JSON.stringify(root.adapterArgs())) return
            root.addonError = error
            root.addonResults = error ? [] : (data.results || []).filter(row => row.compatible !== false || row.verified_peft_lora && row.matches_base)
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
            if (command === "advisor") advisorRead.request(["advisor"])
            if (command === "track-optimize") {
                root.lastOptimization = Object.assign({}, data, {model:job.command[4],engine:job.command[6],failure:error})
                root.optimizationRecord = Object.assign({}, root.optimizationRecord, {status:error ? "failed" : "complete", error:error})
                optimizationRead.request(["optimization-status", root.optimizationId])
            }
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
        tooltipText:"AI Vault  ·  "+root.runningModels.length+" running  ·  "+root.formatMemory((root.inventory.capacity || {}).available_mib)+" available"
        onPressed:root.toggle()
    }
    KeyboardPanel {
        id:panel
        anchorItem:icon;bar:root.bar;owner:root;open:root.opened
        contentWidth: Math.min(root.compactPanel ? 410 : 1500, (screen ? screen.width : 1140)-24)
        contentHeight: Math.min(root.compactPanel ? 340 : 920, (screen ? screen.height : 850)-root.barSize-34)
        borderSpec: Commons.Border.none()
        padding:0
        Loader {
            anchors.fill:parent
            active:root.dashboardRequested
            sourceComponent:Dashboard { vault:root }
        }
    }
}
