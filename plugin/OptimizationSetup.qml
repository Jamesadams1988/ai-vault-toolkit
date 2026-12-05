import QtQuick
import QtQuick.Layouts
import "style"

GridLayout {
    id: setup
    required property var vault
    required property var run
    required property bool wide
    columns: wide ? 2 : 1
    columnSpacing: 8; rowSpacing: 6
    property var plan: ({})
    property var chosen: []
    property string error: ""
    property string preset: "Custom"
    readonly property int context: Number(contextField.text)
    readonly property int sessions: Number(sessionsField.text)
    readonly property bool valid: Number.isInteger(context) && context >= 32 && context <= 262144
                                   && Number.isInteger(sessions) && sessions >= 1 && sessions <= 16
    readonly property var args: ["optimization-plan", run.model || "", "--engine", run.engine || "auto",
        "--context", String(context), "--sessions", String(sessions)]
    readonly property string query: JSON.stringify(args)
    readonly property bool current: !!plan.model && plan.model === run.model &&
        plan.engine === (run.engine || "auto") && plan.context === context && plan.sessions === sessions
    readonly property bool textModel: (vault.library.find(m => m.id === run.model) || {}).kind === "text"
    function toggle(id) {
        chosen = chosen.includes(id) ? chosen.filter(x => x !== id) : chosen.concat([id])
    }
    function goal(name, ctx, n) {
        preset = name
        contextField.text = String(ctx)
        sessionsField.text = String(n)
    }
    onQueryChanged: refresh.restart()
    Component.onCompleted: refresh.restart()
    Timer {
        id: refresh; interval: 180
        onTriggered: {
            setup.error = ""
            if (setup.valid && setup.run.model) reader.request(setup.args)
        }
    }
    VaultRequest {
        id: reader; controller: setup.vault.controller; failureText: "Benchmark plan unavailable"
        onFinished: (data, error) => {
            if (JSON.stringify(job.command.slice(3)) !== setup.query) return
            setup.error = error
            setup.plan = data
            setup.chosen = (data.candidates || []).map(c => c.id)
        }
    }
    PaneOrder {scope:"optimization.setup"; panes:[goalCard, compareCard]; titles:["Workload","Configurations"]}
    SettingsBox {
        id: goalCard
        title: "Workload"; symbol: "settings"
        Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
        VaultUi.Hint {
            Layout.fillWidth: true
            text: setup.textModel ? "Choose the context per session and how many people or agents will generate together." :
                "Compare the available runtime settings with the same generation workload."
        }
        Flow {
            visible: setup.textModel
            Layout.fillWidth: true; spacing: 4
            Repeater {
                model: [["One coder",4096,1],["Deep context",16384,1],["Multiple agents",2048,4]]
                VaultUi.Action {
                    required property var modelData
                    text: modelData[0]; selected: setup.preset === text
                    enabled: modelData[2] === 1 || ["llama","auto"].includes(setup.run.engine)
                    onClicked: setup.goal(text,modelData[1],modelData[2])
                }
            }
        }
        RowLayout {
            visible: setup.textModel; Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                VaultUi.Hint {text:"Tokens per session"}
                VaultUi.Search {
                    id: contextField; Layout.fillWidth: true; implicitHeight: 32
                    text: String(setup.run.context || 2048)
                    placeholderText: "Context"; validator: IntValidator { bottom: 32; top: 262144 }
                    onTextEdited: setup.preset = "Custom"
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                VaultUi.Hint {text:"Concurrent sessions"}
                VaultUi.Search {
                    id: sessionsField; Layout.fillWidth: true; implicitHeight: 32
                    text: String(setup.run.sessions || 1)
                    placeholderText: "Sessions"; validator: IntValidator {bottom: 1; top: 16}
                    enabled: ["llama","auto"].includes(setup.run.engine)
                    onTextEdited: setup.preset = "Custom"
                }
            }
        }
        VaultUi.Hint {
            Layout.fillWidth: true; visible: setup.textModel
            text: "Trials time short generations. Context is the configured slot size. Concurrent tests verify active server slots."
        }
        VaultUi.Section {
            Layout.fillWidth: true; visible: setup.current && setup.plan.ceiling?.tps > 0
            text: "Single-stream GPU ceiling   " + (setup.plan.ceiling?.tps || 0).toLocaleString(Qt.locale(),"f",1) + " tok/s"
        }
        VaultUi.Hint {
            Layout.fillWidth: true; visible: setup.current && setup.textModel
            text: setup.plan.ceiling?.tps ? "Ideal full-GPU decode, from memory bandwidth divided by GGUF weight bytes." : "The single-stream hardware ceiling is unavailable for this model or device."
        }
    }
    SettingsBox {
        id: compareCard
        title: "Configurations to compare"; symbol: "live"
        Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
        VaultUi.Hint {
            Layout.fillWidth: true
            text: !setup.valid ? "Use 32–262144 tokens and 1–16 sessions." : setup.error ||
                (!setup.current ? "Checking the hardware and available runtimes…" :
                setup.chosen.length + " of " + setup.plan.candidates.length + " selected")
        }
        Repeater {
            model: setup.current ? setup.plan.candidates : []
            VaultUi.Action {
                required property var modelData
                readonly property bool checkedByUser: setup.chosen.includes(modelData.id)
                Layout.fillWidth: true
                selected: checkedByUser
                Accessible.role: Accessible.CheckBox
                Accessible.checked: checkedByUser
                text: (checkedByUser ? "✓   " : "○   ") + modelData.engine + "   ·   " + modelData.label + (setup.sessions > 1 ? "   ·   " + modelData.sessions + (modelData.sessions === 1 ? " session" : " sessions") : "")
                onClicked: setup.toggle(modelData.id)
            }
        }
        VaultUi.Hint {
            Layout.fillWidth: true
            text: setup.current && setup.plan.candidates?.length && setup.plan.candidates[0].context > 0 &&
                setup.plan.candidates[0].context !== setup.context ? "Actual trial context   " + setup.plan.candidates[0].context + " tokens per session (model or engine limit)." : ""
            visible: !!text
        }
        VaultUi.Hint {
            Layout.fillWidth: true
            text: (setup.plan.issues || []).join("\n"); visible: setup.current && !setup.chosen.length && !!text
        }
        VaultUi.Action {
            text: "Start comparison"; primary: true
            enabled: setup.current && !reader.busy && setup.chosen.length > 0 && !setup.vault.working
            onClicked: setup.vault.startOptimization(setup.run.model, setup.run.engine, setup.context, setup.sessions, setup.chosen)
        }
    }
}
