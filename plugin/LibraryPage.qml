import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property var vault
    readonly property bool detail: vault.modelDetail && !!vault.selected
    property bool showUnavailable: false
    spacing: 12

    RowLayout {
        Layout.fillWidth: true
        VaultUi.Action {
            visible: page.detail
            text: vault.t("back")
            quiet: true
            onClicked: vault.modelDetail = false
        }
        VaultUi.Heading {
            Layout.fillWidth: true
            text: page.detail ? vault.selected.name : vault.t("library")
            font.pixelSize: page.detail ? 22 : 26
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }
    VaultUi.Scroller {
        id: scroll
        ColumnLayout {
            width: scroll.availableWidth
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true
                visible: !page.detail
                spacing: 4
                VaultUi.Section { visible: vault.runningModels.length > 0; text: vault.t("running") }
                Repeater {
                    model: page.detail ? [] : vault.runningModels
                    VaultUi.ListRow {
                        required property var modelData
                        readonly property var instance: modelData
                        readonly property var definition: vault.library.find(m => m.id === instance.model)
                        title: definition ? definition.name : instance.model || instance.id
                        detail: [vault.t(instance.ready ? "running" : "starting"), instance.id].join("  ·  ")
                        VaultUi.Action {
                            visible: instance.ready && !!instance.harness
                            text: vault.t("open")
                            enabled: !vault.working
                            onClicked: vault.act(["open", instance.harness, "--instance", instance.id], vault.t("opening"))
                        }
                        VaultUi.Action {
                            text: vault.t("stop")
                            enabled: !vault.working
                            onClicked: vault.act(["stop", "--instance", instance.id], vault.t("stopping"))
                        }
                    }
                }
                VaultUi.Section { text: vault.t("downloaded"); Layout.topMargin: vault.runningModels.length ? 12 : 0 }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    visible: !vault.library.length
                    text: vault.loadingStatus ? vault.t("reading") : vault.t("emptyLibrary")
                }
                VaultUi.Action { visible: !vault.library.length; text: vault.t("findHeading"); onClicked: vault.go("find") }
                Repeater {
                    model: page.detail ? [] : vault.library
                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 0
                        VaultUi.ListRow {
                            title: modelData.name
                            detail: [vault.kind(modelData.kind), vault.size(modelData.total_bytes || modelData.bytes)].filter(Boolean).join("  ·  ")
                            VaultUi.Action { text: vault.t("manage"); onClicked: vault.manage(modelData.id) }
                        }
                        VaultUi.Rule {}
                    }
                }
            }
            ColumnLayout {
                visible: page.detail
                Layout.fillWidth: true
                spacing: 10
                VaultUi.Hint { visible: vault.loadingOptions; text: vault.t("readingOptions") }
                VaultUi.Hint { visible: !!vault.optionsError; text: vault.optionsError; Layout.fillWidth: true }
                VaultUi.Action { visible: !!vault.optionsError; text: vault.t("retry"); onClicked: vault.loadOptions() }
                VaultUi.Section { visible: !vault.loadingOptions && !vault.optionsError; text: vault.t("engine") }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: vault.availableEngines
                        VaultUi.Action {
                            required property var modelData
                            text: modelData.name
                            selected: modelData.id === vault.engineId
                            onClicked: vault.engineId = modelData.id
                        }
                    }
                }
                VaultUi.Hint {
                    id: noEngine
                    visible: page.detail && !vault.loadingOptions && !vault.optionsError && !vault.availableEngines.length
                    text: vault.t("noEngine")
                    Layout.fillWidth: true
                }
                VaultUi.Action {
                    visible: noEngine.visible
                    text: vault.t("engineHelp")
                    enabled: !vault.working
                    onClicked: vault.act(["docs"], vault.t("opening"))
                }
                VaultUi.Hint {
                    visible: !!vault.engine
                    Layout.fillWidth: true
                    text: !vault.engine ? "" : vault.engine.optimized ? vault.t("optimized") : vault.engine.can_optimize ? vault.t("optimizeHint") : (vault.engine.reason || vault.t("noOptimize"))
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    VaultUi.Action {
                        visible: !!vault.engine && vault.engine.can_optimize
                        primary: visible && !vault.engine.optimized
                        text: vault.t("optimize")
                        enabled: !vault.working && !vault.loadingOptions
                        onClicked: vault.act(["optimize", vault.selectedId, "--engine", vault.engineId], vault.t("optimizing"))
                    }
                    VaultUi.Action {
                        visible: !!vault.engine && (vault.engine.can_run || vault.engine.optimized)
                        primary: true
                        text: vault.t("start")
                        enabled: !vault.working && !vault.loadingOptions
                        onClicked: vault.act(["run", vault.selectedId, "--engine", vault.engineId], vault.t("starting"))
                    }
                }
                VaultUi.Action {
                    visible: (vault.options.engines || []).some(e => !e.available)
                    text: vault.t(page.showUnavailable ? "hideEngines" : "otherEngines")
                    quiet: true
                    onClicked: page.showUnavailable = !page.showUnavailable
                }
                Repeater {
                    model: page.showUnavailable ? (vault.options.engines || []).filter(e => !e.available) : []
                    VaultUi.Hint {
                        required property var modelData
                        Layout.fillWidth: true
                        text: [modelData.name, modelData.reason].filter(Boolean).join("  ·  ")
                    }
                }
                VaultUi.Section {
                    visible: clients.count > 0
                    text: vault.t("clients")
                    Layout.topMargin: 7
                }
                Repeater {
                    id: clients
                    model: vault.engine ? (vault.options.clients || []).filter(c => c.available && (c.engine_ids || []).includes(vault.engineId)) : []
                    VaultUi.ListRow {
                        required property var modelData
                        readonly property bool configured: (modelData.configured_engines || []).includes(vault.engineId)
                        title: modelData.name
                        detail: configured ? vault.t("configured") : vault.engine && !vault.engine.optimized ? vault.t("setupHint") : ""
                        VaultUi.Action {
                            text: vault.t(configured ? "open" : "setup")
                            enabled: !!vault.engine && vault.engine.optimized && !vault.working && !vault.loadingOptions
                            onClicked: vault.act([configured ? "open-client" : "configure", vault.selectedId, "--engine", vault.engineId, "--client", modelData.id], vault.t(configured ? "opening" : "configuring"))
                        }
                    }
                }
                VaultUi.Action { visible: !!vault.options.adapters_supported; text: vault.t("modelAddons"); onClicked: vault.go("addons") }
            }
        }
    }
}
