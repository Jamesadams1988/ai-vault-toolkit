import QtQuick
import QtQuick.Layouts
import Quickshell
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
    property string page: "find"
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
        return bytes > 0 ? Commons.I18n.formatNumber(bytes / 1000000000, bytes >= 10000000000 ? 0 : 1) + " GB" : ""
    }
    function kind(id) { return id ? strings.t("kind." + id, id) : "" }
    function open() {
        opened = true
        refresh()
        if (page === "find" && source === "catalog") search()
        if (selectedId) loadOptions()
    }
    function close() { opened = false }
    function toggle() { if (opened) close(); else open() }
    function closeForPopoutSwitch() { close() }
    function refresh() { if (!statusJob.busy) statusJob.request(["status"]) }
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
    Timer { interval: root.opened ? 5500 : 30000; repeat: true; running: true; onTriggered: root.refresh() }
    VaultRequest {
        id: statusJob
        controller: root.controller
        failureText: root.t("controllerError")
        onFinished: (data, error) => {
            root.statusError = error
            if (error) return
            root.inventory = data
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
            statusJob.request(["status"])
            if (root.selectedId && job.command[3] !== "download") root.loadOptions()
            if (!error && job.command[3] === "download" && root.page === "find") root.search()
        }
    }
    WidgetButton {
        id: icon
        anchors.fill: parent
        bar: root.bar
        text: root.runningModels.length ? "AI ●" : "AI"
        tooltipText: root.t("title")
        onPressed: root.toggle()
    }
    KeyboardPanel {
        id: panel
        anchorItem: icon
        bar: root.bar
        owner: root
        open: root.opened
        contentWidth: Math.min(590, (screen ? screen.width : 620) - 28)
        contentHeight: Math.min(650, (screen ? screen.height : 780) - root.barSize - 34)
        padding: contentWidth < 430 ? 14 : 22
        ColumnLayout {
            anchors.fill: parent
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                VaultUi.Label { text: root.t("title"); font.pixelSize: 18; font.bold: true; Layout.fillWidth: true }
                VaultUi.Hint {
                    readonly property var resources: root.inventory.hardware || {}
                    readonly property bool gpu: typeof resources.free_mib === "number"
                    readonly property var gib: gpu ? resources.free_mib / 1024 : resources.host_available_bytes / 1073741824
                    visible: gib > 0 && !root.statusError
                    text: visible ? root.t(gpu ? "gpuAvailable" : "ramAvailable").arg(Commons.I18n.formatNumber(gib, 1)) : ""
                }
                VaultUi.Action {
                    text: "×"
                    Accessible.name: root.t("close")
                    quiet: true
                    implicitWidth: 30
                    onClicked: root.close()
                }
            }
            Row {
                spacing: 4
                Repeater {
                    model: ["find", "library", "addons"]
                    Column {
                        required property string modelData
                        spacing: 0
                        VaultUi.Action {
                            id: tab
                            text: root.t(modelData)
                            quiet: true
                            selected: root.page === modelData
                            onClicked: root.go(modelData)
                        }
                        Rectangle { width: tab.width; height: 2; color: parent.modelData === root.page ? Commons.Color.accent : "transparent" }
                    }
                }
            }
            VaultUi.Rule {}
            FindPage { vault: root; visible: root.page === "find"; Layout.fillWidth: true; Layout.fillHeight: true }
            LibraryPage { vault: root; visible: root.page === "library"; Layout.fillWidth: true; Layout.fillHeight: true }
            AddonsPage { vault: root; visible: root.page === "addons"; Layout.fillWidth: true; Layout.fillHeight: true }
            RowLayout {
                Layout.fillWidth: true
                visible: !!(root.activity || root.feedback || root.statusError)
                TextEdit {
                    Layout.fillWidth: true
                    Layout.maximumHeight: 78
                    color: Commons.Color.popups.text
                    font.family: "Inter"
                    font.pixelSize: 12
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    clip: true
                    text: root.activity || root.feedback || root.statusError
                }
                VaultUi.Action {
                    visible: !root.working
                    text: root.feedback ? root.t("dismiss") : root.t("retry")
                    quiet: true
                    onClicked: { if (root.feedback) root.feedback = ""; else root.refresh() }
                }
            }
        }
    }
}
