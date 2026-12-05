import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

VaultUi.Scroller {
    id: page
    required property var vault
    readonly property var run: vault.optimizationRecord
    readonly property var result: run.result || {}
    readonly property bool pending: ["starting", "running"].includes(run.status)
    readonly property bool planning: run.status === "planning"
    readonly property var trials: run.comparisons || (result.trials || []).map((t,i) => ({
        loop:i+1, status:t.status, sessions:t.profile?.sessions, context:t.profile?.context,
        label:t.profile?.cpu_only ? "CPU" : t.engine, engine:t.engine, measurement:t.measurement, note:t.reason
    }))
    readonly property int finished: trials.filter(t => ["passed","failed"].includes(t.status)).length
    readonly property real best: Math.max(0,...trials.map(t => t.measurement?.tokens_per_second || 0))
    readonly property var firstMeasurement: trials.find(t => t.status === "passed")?.measurement || {}
    readonly property real fastest: Math.min(Infinity,...trials.filter(t => t.status === "passed").map(t => t.measurement?.elapsed_seconds ?? Infinity))
    function changeFromFirst(sample) {
        const a = firstMeasurement.tokens_per_second || firstMeasurement.elapsed_seconds
        const b = firstMeasurement.tokens_per_second ? sample?.tokens_per_second : sample?.elapsed_seconds
        if (!a || !b || b === a) return ""
        const pct = (b-a)*100/a
        return (pct>0 ? "+" : "") + pct.toFixed(1) + (firstMeasurement.tokens_per_second ? "% throughput" : "% time") + " vs first pass"
    }
    function metrics(sample) {
        if (!sample) return ""
        const items = []
        if (typeof sample.tokens_per_second === "number") items.push(sample.tokens_per_second.toFixed(1) + " tok/s")
        if (typeof sample.gpu_required_mib === "number") items.push(vault.formatMemory(sample.gpu_required_mib) + " GPU budget")
        return items.join("  ·  ")
    }
    ColumnLayout {
        width: page.availableWidth
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            VaultUi.Action { text: "Back"; onClicked: page.vault.goBack() }
            VaultUi.Heading { text: "Optimization"; Layout.fillWidth: true }
            Controls.BusyIndicator { running: page.pending; visible: running; implicitWidth: 24; implicitHeight: 24 }
        }
        VaultUi.Section {
            Layout.fillWidth: true
            text: page.run.model ? ((page.vault.library.find(m => m.id === page.run.model) || {}).name || page.run.model) + "  ·  " + (page.run.engine || "") + "  ·  " + (page.run.stage || page.run.status) : "No recorded optimization yet"
        }
        VaultUi.Hint { visible: !!(page.result.error || page.run.error); Layout.fillWidth: true; text: page.result.error || page.run.error || ""; color: Theme.red }
        Loader {
            Layout.fillWidth: true; active: page.planning; visible: active
            sourceComponent: OptimizationSetup { vault:page.vault; run:page.run; wide:page.availableWidth > 800 }
        }
        PaneOrder {scope:"optimization.overview"; panes:[kpiRow,trialCard,inspection]; titles:["Live metrics","Trial comparison","Steps and results"]}
        GridLayout {
            id:kpiRow
            visible: !page.planning && !!page.run.model
            columns: page.availableWidth > 760 ? 4 : 2
            Layout.fillWidth: true
            Repeater {
                model: [
                    ["Single-stream GPU ceiling",page.run.ceiling?.tps ? page.run.ceiling.tps.toLocaleString(Qt.locale(), "f", 1) + " tok/s" : "Unavailable",Theme.violet],
                    [page.best || !Number.isFinite(page.fastest) ? "Best observed throughput" : "Best generation time",page.best ? page.best.toLocaleString(Qt.locale(), "f", 1)+" tok/s" : Number.isFinite(page.fastest) ? page.fastest.toFixed(2)+" s" : "Unmeasured",Theme.cyan],
                    ["Completed loops",page.finished + " / " + (page.run.loops_total || page.trials.length),Theme.amber],
                    ["Current step",page.run.stage || page.run.status || "—",Theme.text]
                ]
                Item {
                    required property var modelData
                    Layout.fillWidth: true; Layout.preferredWidth: 1; implicitHeight: stats.implicitHeight + 14
                    Surface { anchors.fill: parent; tint: parent.modelData[2]; emphasis:.6; radius:6 }
                    ColumnLayout {
                        id:stats; anchors {left:parent.left;right:parent.right;verticalCenter:parent.verticalCenter;margins:9}
                        spacing:1
                        VaultUi.Hint {text:parent.parent.modelData[0]; Layout.fillWidth:true}
                        VaultUi.Section {text:parent.parent.modelData[1]; color:parent.parent.modelData[2]; Layout.fillWidth:true; font.pixelSize:17}
                    }
                }
            }
        }
        SettingsBox {
            id:trialCard
            visible: !page.planning && !!page.run.model
            title: "Trial comparison"; symbol:"live"
            OptimizationCurve {trials:page.trials}
            Repeater {
                model:page.trials
                VaultUi.Label {
                    required property var modelData
                    Layout.fillWidth:true
                    color:modelData.status === "failed" ? Theme.red : Theme.text
                    text:["#" + modelData.loop, modelData.label, modelData.context ? modelData.context+" tokens/session" : "",
                          modelData.sessions ? modelData.sessions+" session"+(modelData.sessions===1?"":"s") : "",
                          modelData.status, page.metrics(modelData.measurement), page.changeFromFirst(modelData.measurement), modelData.status==="failed"?modelData.note:""].filter(Boolean).join("   ·   ")
                }
            }
            VaultUi.Hint {
                visible:page.run.ceiling?.tps > 0
                Layout.fillWidth:true
                text: "The ideal GPU ceiling assumes one dense stream fully on the device. Measured throughput combines output across simultaneous sessions and includes request time."
            }
        }
        GridLayout {
            id:inspection
            visible: !page.planning
            Layout.fillWidth: true
            columns: page.availableWidth > 850 ? 2 : 1
            PaneOrder {scope:"optimization.results"; panes:[stepCard,resultColumn]; titles:["Benchmark steps","Recipes and advisor"]}
            SettingsBox {
                id:stepCard
                title: "Benchmark steps"; symbol: "live"
                Layout.preferredWidth: 3; Layout.alignment: Qt.AlignTop
                Repeater {
                    model: page.run.events || []
                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 2
                        VaultUi.Section {
                            Layout.fillWidth: true
                            text: Qt.formatTime(new Date(parent.modelData.time * 1000), "hh:mm:ss") + "  ·  " + parent.modelData.stage
                        }
                        VaultUi.Label { Layout.fillWidth: true; text: parent.modelData.message }
                        VaultUi.Hint {
                            Layout.fillWidth: true
                            text: [parent.modelData.context ? parent.modelData.context + " tokens" : "", parent.modelData.sessions ? parent.modelData.sessions + " session(s)" : "", page.metrics(parent.modelData.measurement)].filter(Boolean).join("  ·  ")
                            visible: !!text
                        }
                        VaultUi.Rule {}
                    }
                }
            }
            ColumnLayout {
                id:resultColumn
                Layout.fillWidth: true; Layout.preferredWidth: 2; Layout.alignment: Qt.AlignTop
                SettingsBox {
                    title: "Winning recipes"; symbol: "save"
                    VaultUi.Hint { visible: !(page.result.recipes || []).length; text: page.pending ? "Waiting for a successful trial." : "No saved recipe from this run."; Layout.fillWidth: true }
                    Repeater {
                        model: page.result.recipes || []
                        VaultUi.Label {
                            required property var modelData
                            Layout.fillWidth: true
                            text: [modelData.engine, modelData.context ? modelData.context + " tokens/session" : "",
                                   modelData.profile?.sessions ? modelData.profile.sessions + " session(s)" : "",
                                   page.metrics(modelData.measurement),
                                   modelData.target_verified === false ? "Only the lower-concurrency trial passed" : ""].filter(Boolean).join("  ·  ")
                        }
                    }
                }
                SettingsBox {
                    title: "Advisor conversation"; symbol: "addons"
                    VaultUi.Hint {
                        Layout.fillWidth: true; visible: !(page.run.conversation || []).length
                        text: "Choose a default LLM in Settings to discuss the plan and measured results. Its prompts and replies appear here during the comparison."
                    }
                    Repeater {
                        model: page.run.conversation || []
                        ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            VaultUi.Section { Layout.fillWidth: true; text: parent.modelData.role === "user" ? "Prompt sent to advisor" : parent.modelData.model || "Advisor" }
                            VaultUi.Label { Layout.fillWidth: true; text: parent.modelData.text }
                            VaultUi.Rule {}
                        }
                    }
                }
            }
        }
    }
}
