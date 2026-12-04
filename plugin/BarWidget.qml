import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons as Commons

BarWidget {
    id: root
    moduleName: "local.ai-vault"
    property bool opened: false
    property var inventory: ({models: [], harnesses: [], runtime: {active:false}})
    property string selectedId: "qwen38-27b"
    property string selectedHarness: "llama"
    property int contextSize: 32768
    property string selectedProfileId: ""
    property string selectedInstanceId: "primary"
    property int sessionCount: 1
    readonly property string controller: setting("controller", Quickshell.env("AI_VAULT_COMMAND") || "ai-vault")
    property string workspace: setting("workspace", Quickshell.env("HOME") || "")
    readonly property var selectedProfile: ((selected || {}).profiles || []).find(p => p.id === selectedProfileId) || null
    readonly property var selectedInstance: (inventory.instances || []).find(i => i.id === selectedInstanceId) || null
    readonly property var sharedAgent: (inventory.instances || []).find(i => i.id === "qwen4-agents" && i.active) || null
    readonly property bool benchmarkBusy: (inventory.benchmarks || []).some(b => b.active && b.uses_gpu !== false)
    property string message: ""
    property bool unavailable: false
    property bool initialSelection: true
    property bool moreControls: false
    property string selectedTaskId: ""
    readonly property var selected: inventory.models.find(m => m.id === selectedId) || null
    readonly property bool measuredChoicesOnly: !!selected && selected.engine === "b12987-qwen4"
    readonly property var taskPresets: inventory.task_presets || []
    readonly property var selectedTask: taskPresets.find(t => t.id === selectedTaskId && t.model === selectedId && t.profile === selectedProfileId) || null
    readonly property var resources: inventory.hardware || ({})
    readonly property bool launchAvailable: !benchmarkBusy && !unavailable && !action.running &&
        !!selected && selected.ready && (measuredChoicesOnly ? !!selectedProfile : !selectedProfileId || !!selectedProfile) &&
        selected.harnesses.indexOf(selectedHarness) >= 0 && inventory.harnesses.some(h => h.id === selectedHarness && h.installed)
    readonly property color foreground: Commons.Color.menu.text
    readonly property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.6)
    readonly property bool popoutSwitchClosing: false
    Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
    implicitWidth: icon.implicitWidth
    implicitHeight: icon.implicitHeight
    function supports(command) {
        return !inventory.commands || inventory.commands.indexOf(command) >= 0;
    }
    function placement(profile) {
        if (!profile) return "";
        var details = [];
        if (profile.native_kv_dtype) {
            if (profile.engine) details.push("Engine " + profile.engine);
            details.push("KV cache " + profile.native_kv_dtype);
            if (profile.text_only) details.push("Text only");
            return details.join(" · ");
        }
        if (profile.gpu_layers < 99) details.push(profile.gpu_layers + " GPU layers");
        if (profile.cpu_moe_layers) details.push(profile.cpu_moe_layers + " expert layers in system RAM");
        if (profile.cpu_ffn_layers) details.push(profile.cpu_ffn_layers + " feed-forward layers in system RAM");
        details.push(profile.no_kv_offload ? "Context cache in system RAM" : "Context cache on GPU");
        details.push("Processing batch " + (profile.ubatch || 128));
        return details.join(" · ");
    }
    function rate(value) {
        return typeof value === "number" && isFinite(value) ? value.toFixed(value > 0 && value < 0.1 ? 3 : 1) + " tok/s" : "—";
    }
    function duration(value) {
        if (typeof value !== "number" || !isFinite(value)) return "—";
        if (value >= 3600) return (value / 3600).toFixed(1) + "h";
        if (value >= 60) return (value / 60).toFixed(1) + "min";
        return value.toFixed(1) + "s";
    }
    function measurements(model, profile) {
        if (!model || !profile) return "";
        var details = [];
        if (["image", "video", "audio", "speech"].indexOf(model.kind) >= 0) {
            if (typeof profile.wall_seconds === "number") details.push("Measured generation time " + duration(profile.wall_seconds));
            var files = (profile.output_files || []).map(path => path.split("/").pop());
            if (files.length) details.push(files.length + (files.length === 1 ? " output · " : " outputs · ") + files.join(", "));
        } else {
            if (typeof profile.mean_decode_tps === "number") details.push("Generation per request " + rate(profile.mean_decode_tps));
            if (typeof profile.aggregate_tps === "number") details.push("Output including prompt/tools " + rate(profile.aggregate_tps));
            if (typeof profile.median_ttft_seconds === "number") details.push("First token " + duration(profile.median_ttft_seconds));
            if (typeof profile.minimum_gpu_free_mib === "number")
                details.push(strings.t("peakFreeVram").arg(gib(profile.minimum_gpu_free_mib)));
            if (typeof profile.gpu_reserve_mib === "number") details.push("Tested reserve " + gib(profile.gpu_reserve_mib));
        }
        return details.join(" · ");
    }
    function combinationSlot(config) {
        var model = inventory.models.find(m => m.id === config.model);
        if (model && ["text", "computer-use"].indexOf(model.kind) < 0) return config.model;
        return config.model + " " + config.sessions + "×" + (config.context || 0).toLocaleString();
    }
    function codingMeasurements(profile) {
        if (!profile || typeof profile.coding_median_tps !== "number") return "";
        var details = ["Coding · " + rate(profile.coding_median_tps) + " per session (median)"];
        if (typeof profile.coding_aggregate_tps === "number")
            details.push(rate(profile.coding_aggregate_tps) + " combined decode");
        if (typeof profile.coding_end_to_end_tps === "number")
            details.push(rate(profile.coding_end_to_end_tps) + " combined end-to-end");
        if (typeof profile.coding_correct === "number" && profile.coding_requests)
            details.push(profile.coding_correct + "/" + profile.coding_requests + " tasks passed");
        return details.join(" · ");
    }
    function longContextMeasurements(profile) {
        if (!profile) return "";
        var requests = (profile.replicated_long_context || []).filter(r => r.source === profile.source);
        if (!requests.length) return "";
        var shortestPrompt = Math.min(...requests.map(r => r.prompt_tokens));
        var slowestFirstToken = Math.max(...requests.map(r => r.ttft_seconds));
        return strings.t("longContextMeasurement").arg(Commons.I18n.formatNumber(shortestPrompt, 0)).arg(duration(slowestFirstToken));
    }
    function open() { opened = true; refresh(); }
    function close() { opened = false; }
    function toggle() { if (opened) close(); else open(); }
    function closeForPopoutSwitch() { close(); }
    function refresh() {
        if (query.running) return;
        query.command = [root.controller, "status"].concat(opened ? ["--usage"] : []);
        query.running = true;
    }
    function act(args) {
        if (action.running) return;
        message = "";
        action.command = [root.controller].concat(args);
        action.running = true;
    }
    function selectProfile(preset) {
        selectedProfileId = preset.id;
        contextSize = preset.context;
        sessionCount = preset.sessions || 1;
    }
    function selectModel(model) {
        selectedTaskId = "";
        selectedId = model.id;
        selectedHarness = model.harnesses[0];
        contextSize = model.context || 32768;
        selectedProfileId = ""; sessionCount = 1;
        if ((model.profiles || []).length) {
            selectProfile(model.profiles[0]);
        }
        message = "";
    }
    function selectTask(task) {
        var model = inventory.models.find(m => m.id === task.model);
        var profile = model && (model.profiles || []).find(p => p.id === task.profile);
        if (!profile) { message = "This preset is unavailable in the current inventory."; messageTimer.restart(); return; }
        selectModel(model);
        selectProfile(profile);
        selectedTaskId = task.id;
    }
    function startModel(add) {
        var args = ["start", selectedId, selectedHarness, String(contextSize), "--sessions", String(sessionCount)];
        if (selectedProfileId) args = args.concat(["--profile", selectedProfileId]);
        if (add) args.push("--add");
        act(args);
    }
    function agentLabel(id, name) {
        var model = selectedInstance ? selectedInstance.model : selectedId;
        var trial = (inventory.harness_tests || []).find(t => t.model === model && t.harness === id);
        if (!trial) return name;
        return name + (trial.passed ? " ✓" : " · " + trial.status);
    }
    function agentCapability(id) {
        if (unavailable) return { enabled: false, reason: "Vault status unavailable" };
        if (!selectedInstance) return { enabled: false, reason: "Select a running instance" };
        return (selectedInstance.agent_capabilities || {})[id] || { enabled: false, reason: "Compatibility unavailable" };
    }
    function launchAgent(id) {
        if (!agentCapability(id).enabled || agentLauncher.running) return;
        agentLauncher.command = ["xdg-terminal-exec", root.controller, "agent", id, "--instance", selectedInstance.id, "--workspace", workspace];
        agentLauncher.running = true;
    }
    Process { id: agentLauncher }
    function gib(mib) { return mib === undefined || mib === null ? "—" : Commons.I18n.formatNumber(mib / 1024, 1) + " GiB"; }
    function gb(bytes) { return Commons.I18n.formatNumber((bytes || 0) / 1000000000, 1) + " GB"; }
    function ram(bytes) { return typeof bytes === "number" ? gib(bytes / 1048576) : "—"; }
    function usageSummary(usage) {
        if (!usage) return "";
        var facts = [];
        if (typeof usage.active_requests === "number") facts.push(Commons.I18n.formatNumber(usage.active_requests, 0) + " active requests");
        if (typeof usage.generated_tokens === "number") facts.push(Commons.I18n.formatNumber(usage.generated_tokens, 0) + " generated tokens");
        if (typeof usage.prompt_tokens === "number") facts.push(Commons.I18n.formatNumber(usage.prompt_tokens, 0) + " processed prompt tokens");
        if (typeof usage.cached_prompt_tokens === "number") facts.push(Commons.I18n.formatNumber(usage.cached_prompt_tokens, 0) + " cached prompt tokens");
        var rates = [];
        if (typeof usage.decode_tps === "number") rates.push("decode " + rate(usage.decode_tps));
        if (typeof usage.prefill_tps === "number") rates.push("prefill " + rate(usage.prefill_tps));
        if (rates.length) facts.push(rates.join(" · ") + (usage.rate_window === "since_last_scrape" ? " (since last sample)" : usage.rate_window === "engine_lifetime" ? " (since engine start)" : ""));
        return facts.join(" · ");
    }
    function phase(instance) {
        if (instance.ready) return "Ready";
        if (instance.state === "failed") return "Failed" + (instance.result ? " · " + instance.result : "");
        return instance.active ? "Starting" : instance.state || "Unknown";
    }
    Process {
        id: query
        onExited: (code, status) => { if (code !== 0) root.unavailable = true; }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var result = JSON.parse(text);
                    if (result.error) { root.unavailable = true; return; }
                    root.inventory = result; root.unavailable = false;
                    if (!result.models.some(m => m.id === root.selectedId) && result.models.length)
                        root.selectModel(result.models[0]);
                    if (root.measuredChoicesOnly && !root.selectedProfile && root.selected.profiles.length)
                        root.selectProfile(root.selected.profiles[0]);
                    if (root.initialSelection && result.runtime.active && result.models.some(m => m.id === result.runtime.model)) {
                        root.selectedId = result.runtime.model;
                        root.selectedHarness = result.runtime.harness;
                        root.contextSize = result.runtime.context || 32768;
                        root.sessionCount = result.runtime.sessions || 1;
                        root.selectedProfileId = (result.runtime.profile || {}).id || "";
                        if (root.selectedProfileId === "custom") root.selectedProfileId = "";
                        root.selectedInstanceId = result.runtime.id || "primary";
                    }
                    if (root.initialSelection && !result.runtime.active && !root.selectedProfileId) {
                        var model = result.models.find(m => m.id === root.selectedId);
                        var presets = model ? (model.profiles || []) : [];
                        var preset = presets.find(p => p.context === root.contextSize && p.sessions === root.sessionCount && p.evidence === "full-context") || presets[0];
                        if (preset) {
                            root.selectedProfileId = preset.id;
                            root.contextSize = preset.context;
                            root.sessionCount = preset.sessions;
                        }
                    }
                    root.initialSelection = false;
                } catch (e) { root.unavailable = true; }
            }
        }
    }
    Process {
        id: action
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var result = JSON.parse(text);
                    if (!result.error && typeof result.instance === "string") root.selectedInstanceId = result.instance;
                    root.message = result.error || result.message || "";
                    messageTimer.restart();
                }
                catch (e) { root.message = strings.t("error"); }
                root.refresh();
            }
        }
    }
    Timer { id: messageTimer; interval: 8000; onTriggered: root.message = "" }
    Timer { interval: root.opened ? 3000 : 15000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }
    WidgetButton {
        id: icon
        anchors.fill: parent
        bar: root.bar
        text: root.inventory.runtime.active ? "AI ●" : "AI"
        tooltipText: strings.t("tooltip")
        onPressed: root.toggle()
    }
    component Plain: Text {
        textFormat: Text.PlainText
        color: root.foreground
        font.pixelSize: 13
    }
    component Action: Rectangle {
        id: control
        required property string label
        property color tint: "#88c0d0"
        signal clicked()
        implicitWidth: caption.implicitWidth + 24
        implicitHeight: 34
        radius: 8
        opacity: enabled ? 1 : 0.32
        color: Qt.rgba(tint.r, tint.g, tint.b, 0.13)
        border.color: Qt.rgba(tint.r, tint.g, tint.b, 0.4)
        Plain { id: caption; anchors.centerIn: parent; text: control.label; font.pixelSize: 12; font.bold: true }
        MouseArea { anchors.fill: parent; enabled: control.enabled; cursorShape: Qt.PointingHandCursor; onClicked: control.clicked() }
    }
    KeyboardPanel {
        id: panel
        anchorItem: icon
        bar: root.bar
        owner: root
        open: root.opened
        contentWidth: 940
        contentHeight: 900
        padding: 20
        ColumnLayout {
            anchors.fill: parent
            spacing: 12
            Item {
                Layout.fillWidth: true
                implicitHeight: 48
                Column {
                    anchors.left: parent.left
                    spacing: 3
                    Plain { text: strings.t("title"); font { pixelSize: 23; bold: true } }
                    Plain { text: strings.t("subtitle"); color: root.muted; font.pixelSize: 11 }
                }
                Action { anchors.right: parent.right; label: "×"; onClicked: root.close() }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 93
                radius: 8
                color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 10; spacing: 5
                    RowLayout {
                        Layout.fillWidth: true
                        Plain { text: root.unavailable ? strings.t("offline") : (strings.t("archive") + " · ") + root.gb(root.inventory.archive_bytes || root.inventory.downloaded_bytes); Layout.fillWidth: true; font.pixelSize: 11 }
                        Plain { visible: root.inventory.limit_bytes > 0; text: strings.t("limit").arg(root.gb(root.inventory.limit_bytes)); font.pixelSize: 10; color: root.muted }
                    }
                    Plain { text: "VRAM  " + root.gib(root.resources.used_mib) + " used  ·  " + root.gib(root.resources.free_mib) + " free  /  " + root.gib(root.resources.total_mib); font.pixelSize: 12; color: "#88c0d0" }
                    Plain {
                        Layout.fillWidth: true; font.pixelSize: 11; color: root.muted
                        text: "After running reservations  ·  " + root.gib(root.resources.allocatable_mib) + " VRAM  ·  " + root.ram(root.resources.host_allocatable_bytes) + " host RAM  ·  " + root.gib(root.resources.reserve_mib) + " desktop reserve"
                    }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 4; radius: 2
                        color: "#353946"
                        Rectangle { height: parent.height; radius: 2; width: parent.width * Math.min(1, (root.resources.used_mib || 0) / Math.max(1, root.resources.total_mib || 1)); color: root.resources.free_mib < root.resources.reserve_mib ? "#bf8080" : "#88c0d0" }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true; spacing: 6; visible: root.taskPresets.length > 0
                Repeater {
                    model: root.taskPresets
                    Action {
                        required property var modelData
                        label: modelData.label
                        tint: root.selectedTask && root.selectedTask.id === modelData.id ? "#a3be8c" : "#88c0d0"
                        enabled: !root.unavailable && root.inventory.models.some(m => m.id === modelData.model && (m.profiles || []).some(p => p.id === modelData.profile))
                        onClicked: root.selectTask(modelData)
                    }
                }
            }
            Plain {
                Layout.fillWidth: true; visible: !!root.selectedTask; font.pixelSize: 11; color: root.muted; wrapMode: Text.WordWrap
                text: root.selectedTask ? root.selectedTask.reason || "" : ""
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 16
                ScrollView {
                    Layout.preferredWidth: 285
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth
                    Column {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: root.inventory.models
                            Rectangle {
                                required property var modelData
                                width: 280
                                height: 57
                                radius: 8
                                color: root.selectedId === modelData.id ? "#303b4a" : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.035)
                                border.color: root.selectedId === modelData.id ? "#88c0d0" : "transparent"
                                Column {
                                    anchors.fill: parent; anchors.margins: 9; spacing: 5
                                    Plain { width: parent.width; text: modelData.name; elide: Text.ElideRight; font { pixelSize: 11; bold: true } }
                                    Plain { text: modelData.kind.toUpperCase() + " · " + (modelData.ready ? strings.t("ready") : root.gb(modelData.bytes) + " / " + root.gb(modelData.total_bytes)); color: modelData.ready ? "#a3be8c" : root.muted; font.pixelSize: 10 }
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.selectModel(modelData) }
                            }
                        }
                    }
                }
                ScrollView {
                    Layout.fillWidth: true; Layout.fillHeight: true; clip: true; contentWidth: availableWidth
                    ColumnLayout {
                    width: parent.width
                    spacing: 10
                    Plain { Layout.fillWidth: true; text: root.selected ? root.selected.name : strings.t("waiting"); wrapMode: Text.WordWrap; font { pixelSize: 17; bold: true } }
                    Plain { Layout.fillWidth: true; text: root.selected ? ((root.selectedProfile || {}).native_kv_dtype ? "Archived weights · " : "") + root.selected.quant : ""; color: "#88c0d0"; font.pixelSize: 11 }
                    Plain { Layout.fillWidth: true; text: root.selected ? root.selected.description : ""; wrapMode: Text.WordWrap; color: root.muted; font.pixelSize: 12 }
                    Plain { text: root.selected && root.selected.ready ? strings.t("ready") : strings.t("pending"); color: root.selected && root.selected.ready ? "#a3be8c" : "#ebcb8b"; font.pixelSize: 11 }
                    Plain {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 11
                        text: root.selectedProfile ? (root.selectedProfile.evidence_label || root.selectedProfile.evidence || "") + "  ·  " + root.gib(root.selectedProfile.gpu_required_mib) + " VRAM budget  ·  " + root.ram(root.selectedProfile.host_required_bytes) + " host RAM budget" : root.measuredChoicesOnly ? "Awaiting a measured launch profile" : "Custom configuration · the controller checks admission at launch"
                        color: root.selectedProfile && root.selectedProfile.recommended !== false ? "#a3be8c" : root.muted
                    }
                    Plain {
                        visible: !!root.selectedProfile; Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 11
                        text: root.unavailable ? "Vault status unavailable" : !root.selectedProfile || !root.selectedProfile.fit ? "Fit unavailable" : root.selectedProfile.fit.fits ? "Fits alongside current workloads" : root.selectedProfile.fit.reason || "Does not fit"
                        color: !root.unavailable && root.selectedProfile && root.selectedProfile.fit && root.selectedProfile.fit.fits ? "#a3be8c" : "#ebcb8b"
                    }
                    Plain { visible: text.length > 0; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: root.measurements(root.selected, root.selectedProfile); color: root.muted; font.pixelSize: 11 }
                    Plain { visible: text.length > 0; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: root.codingMeasurements(root.selectedProfile); color: root.muted; font.pixelSize: 11 }
                    Plain { visible: text.length > 0; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: root.longContextMeasurements(root.selectedProfile); color: root.muted; font.pixelSize: 11 }
                    Plain { visible: !!root.selectedProfile && root.selected && (root.selected.kind === "text" || root.selected.kind === "computer-use"); Layout.fillWidth: true; wrapMode: Text.WordWrap; text: root.placement(root.selectedProfile); font.pixelSize: 11; color: root.muted }
                    Repeater {
                        model: (root.selectedProfile || {}).harness_speeds || []
                        Plain { required property var modelData; Layout.fillWidth: true; text: modelData.harness + " coding generation: " + root.rate(modelData.mean_decode_tps); font.pixelSize: 11; color: root.muted }
                    }
                    Plain { text: "Launch profile"; font.bold: true; font.pixelSize: 11 }
                    ComboBox {
                        id: profilePicker
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        model: (root.selected || {}).profiles || []
                        textRole: "name"
                        currentIndex: profilePicker.model.findIndex(p => p.id === root.selectedProfileId)
                        displayText: root.selectedProfile ? root.selectedProfile.name : root.measuredChoicesOnly ? "No measured preset available" : "Custom configuration"
                        onActivated: index => { root.selectedTaskId = ""; root.selectProfile(profilePicker.model[index]); }
                    }
                    Plain { visible: !!root.selectedProfile; text: root.selectedProfileId; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere; color: root.muted; font.pixelSize: 10 }
                    Action {
                        readonly property bool alreadyActive: !!root.sharedAgent && root.sharedAgent.ready && (root.sharedAgent.profile || {}).id === root.selectedProfileId
                        visible: root.supports("switch-agent") && !!root.selectedProfile && root.selectedProfile.shared_agent_eligible === true
                        label: alreadyActive ? strings.t("activeSharedAgent") : strings.t("useSharedAgent")
                        enabled: root.launchAvailable && !alreadyActive
                        onClicked: root.act(["switch-agent", root.selectedProfileId])
                    }
                    Plain { visible: root.selected && root.selected.kind === "text" && !root.measuredChoicesOnly; text: strings.t("context"); font.bold: true; font.pixelSize: 11 }
                    Row {
                        visible: root.selected && root.selected.kind === "text" && !root.measuredChoicesOnly
                        spacing: 6
                        Repeater {
                            model: [8192, 16384, 32768, 65536, 131072, 262144, (root.selected || {}).extended_max_context || 1010000]
                            Action {
                                required property int modelData
                                label: modelData >= 1000000 ? "1M" : Math.round(modelData / 1024) + "K"
                                tint: root.contextSize === modelData ? "#a3be8c" : "#717785"
                                onClicked: { root.contextSize = modelData; root.selectedProfileId = ""; }
                            }
                        }
                    }
                    RowLayout {
                        visible: root.selected && root.selected.kind === "text" && !root.measuredChoicesOnly
                        Plain { text: "Concurrent sessions"; font.pixelSize: 11 }
                        SpinBox { from: 1; to: 128; value: root.sessionCount; editable: true; onValueModified: { root.sessionCount = value; root.selectedProfileId = ""; } }
                    }
                    Plain { text: strings.t("harnesses"); font { pixelSize: 12; bold: true } }
                    Repeater {
                        model: root.inventory.harnesses
                        Rectangle {
                            required property var modelData
                            readonly property bool compatible: root.selected && root.selected.harnesses.indexOf(modelData.id) >= 0
                            Layout.fillWidth: true
                            implicitHeight: 43
                            radius: 7
                            opacity: compatible && modelData.installed ? 1 : 0.34
                            color: compatible ? "#273b3b" : "#282a32"
                            border.color: compatible ? "#75b4a4" : "#555965"
                            Column {
                                anchors.fill: parent; anchors.margins: 8; spacing: 3
                                Plain { text: modelData.name; font.pixelSize: 11; font.bold: true }
                                Plain { text: !compatible ? (modelData.note || strings.t("incompatible")) : !modelData.installed ? strings.t("installing") : root.selectedHarness === modelData.id ? "Selected" : "Available"; color: root.muted; font.pixelSize: 9; width: parent.width; elide: Text.ElideRight }
                            }
                            MouseArea { anchors.fill: parent; enabled: parent.compatible && modelData.installed; onClicked: root.selectedHarness = modelData.id }
                        }
                    }
                    Plain { text: "Running instances"; font.bold: true; font.pixelSize: 12 }
                    Plain { visible: !(root.inventory.instances || []).length; text: "No managed instances running"; color: root.muted; font.pixelSize: 11 }
                    Repeater {
                        model: root.inventory.instances || []
                        ColumnLayout {
                            id: instanceRow
                            required property var modelData
                            Layout.fillWidth: true
                            RowLayout {
                                Layout.fillWidth: true
                                Action { label: instanceRow.modelData.id; tint: root.selectedInstanceId === instanceRow.modelData.id ? "#a3be8c" : "#88c0d0"; onClicked: root.selectedInstanceId = instanceRow.modelData.id }
                                Plain { Layout.fillWidth: true; text: root.phase(instanceRow.modelData); color: instanceRow.modelData.ready ? "#a3be8c" : "#ebcb8b"; font.pixelSize: 11 }
                            }
                            Plain {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 10; color: root.muted
                                text: modelData.model + " · " + (["llama", "llama-inkling", "northcua"].indexOf(modelData.harness) >= 0 ? modelData.sessions + " × " + Commons.I18n.formatNumber(modelData.context, 0) + " tokens · " : "") + (modelData.url || "")
                            }
                            Plain {
                                visible: !!instanceRow.modelData.profile; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere; color: root.muted; font.pixelSize: 10
                                text: instanceRow.modelData.profile ? [instanceRow.modelData.profile.name, instanceRow.modelData.profile.id].filter(Boolean).join(" · ") : ""
                            }
                            Plain {
                                Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 11
                                visible: !root.unavailable && modelData.id === root.selectedInstanceId && text.length > 0
                                text: root.usageSummary(modelData.usage)
                            }
                        }
                    }
                    Plain { text: "Model combinations"; font.bold: true; font.pixelSize: 12 }
                    Plain { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: "Pairs marked verified passed simultaneous full-context requests. VRAM budgets use individual measurements. Start each profile as a new instance."; color: root.muted; font.pixelSize: 11 }
                    Repeater {
                        model: (root.inventory.combinations || []).filter(c => c.fit.fits || c.evidence === "full-context-pair").slice(0, 8)
                        Plain { required property var modelData; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: modelData.configurations.map(c => root.combinationSlot(c)).join(" + ") + " · " + root.gib(modelData.gpu_required_mib) + " · " + (modelData.evidence === "full-context-pair" ? "verified together" : "estimated") + ((modelData.per_model_generation || []).length ? " · " + modelData.per_model_generation.map(m => m.model + " " + root.rate(m.mean_decode_tps)).join(" / ") : ""); font.pixelSize: 11; color: "#88c0d0" }
                    }
                    Plain { visible: root.supports("agent"); text: "Coding harnesses"; font.bold: true; font.pixelSize: 12 }
                    Plain { visible: root.supports("agent"); Layout.fillWidth: true; text: "The selected agent opens in this project folder. Hermes uses your local account’s file permissions."; wrapMode: Text.WordWrap; color: root.muted; font.pixelSize: 11 }
                    TextField { visible: root.supports("agent"); Layout.fillWidth: true; text: root.workspace; placeholderText: "Project folder"; onTextEdited: root.workspace = text }
                    Plain { visible: root.supports("agent") && !root.selectedInstance; text: "Select a running instance to see agent availability."; color: root.muted; font.pixelSize: 11 }
                    Repeater {
                        model: root.supports("agent") ? (root.inventory.agents || []) : []
                        RowLayout {
                            id: agentRow
                            required property var modelData
                            readonly property var capability: root.agentCapability(modelData.id)
                            Layout.fillWidth: true
                            Action { label: root.agentLabel(agentRow.modelData.id, agentRow.modelData.name); enabled: agentRow.capability.enabled && !agentLauncher.running; onClicked: root.launchAgent(agentRow.modelData.id) }
                            Plain { visible: !!root.selectedInstance && !agentRow.capability.enabled; Layout.fillWidth: true; text: agentRow.capability.reason || ""; color: root.muted; font.pixelSize: 10; wrapMode: Text.WordWrap }
                        }
                    }
                    }
                }
            }
            Plain {
                Layout.fillWidth: true
                text: root.message || (root.unavailable ? strings.t("offline") : "") || (root.benchmarkBusy ? "GPU benchmarks running · model launch resumes when testing finishes" : "") || ((root.inventory.errors || []).length ? root.inventory.errors.join("\n") : "") || (root.selectedInstance ? "Selected instance · " + root.selectedInstance.id + " · " + root.phase(root.selectedInstance) : (root.inventory.instances || []).length ? "Choose an instance for controls" : !root.inventory.runtime.active ? strings.t("stopped") : strings.t("running"))
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: "#ebcb8b"
                font.pixelSize: 11
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Action { label: "Start new instance"; enabled: root.launchAvailable && (!root.selectedProfile || !!(root.selectedProfile.fit || {}).fits); tint: "#a3be8c"; onClicked: root.startModel(true) }
                Action { label: "Stop selected"; tint: "#bf8080"; enabled: !root.unavailable && !!root.selectedInstance && !action.running; onClicked: root.act(["stop", "--instance", root.selectedInstance.id]) }
                Action { label: strings.t("open"); enabled: !root.unavailable && !action.running && !!(root.selectedInstance ? root.selectedInstance.ready : !(root.inventory.instances || []).length && root.inventory.runtime.ready); onClicked: root.act(["open", root.selectedInstance ? root.selectedInstance.harness : root.inventory.runtime.harness].concat(root.selectedInstance ? ["--instance", root.selectedInstance.id] : [])) }
                Action { label: root.moreControls ? "Fewer controls" : "More controls"; onClicked: root.moreControls = !root.moreControls }
            }
            RowLayout {
                visible: root.moreControls; Layout.fillWidth: true; spacing: 8
                Action { label: "Start or replace primary"; enabled: root.launchAvailable; onClicked: root.startModel(false) }
                Action { visible: root.supports("stop-benchmarks"); label: "Stop all models and tests"; enabled: !root.unavailable && (root.inventory.runtime.active || root.benchmarkBusy) && !action.running; tint: "#bf8080"; onClicked: root.act(["stop", "--benchmarks"]) }
            }
            Row {
                spacing: 8
                Action { label: strings.t("folder"); onClicked: root.act(["folder"]) }
                Action { label: "Results & examples"; onClicked: root.act(["results"]) }
                Action { label: strings.t("docs"); onClicked: root.act(["docs"]) }
                Action { visible: root.supports("downloads"); label: strings.t("resume"); enabled: root.inventory.storage_location !== "ssd"; onClicked: root.act(["downloads"]) }
                Action { label: strings.t("logs"); onClicked: root.act(["logs"]) }
            }
        }
    }
}
