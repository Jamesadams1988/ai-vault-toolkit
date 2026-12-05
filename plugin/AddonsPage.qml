import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property var vault
    property bool picking: false
    spacing: 10
    VaultUi.Heading { text: vault.t("addons") }
    VaultUi.Hint { Layout.fillWidth: true; text: vault.t("addonIntro") }
    VaultUi.Hint { Layout.fillWidth: true; visible: !vault.library.length; text: vault.loadingStatus ? vault.t("reading") : vault.t("noBase") }
    VaultUi.Action { visible: !vault.library.length; text: vault.t("findHeading"); onClicked: vault.go("find") }
    RowLayout {
        Layout.fillWidth: true
        visible: !!vault.selected
        VaultUi.Label {
            Layout.fillWidth: true
            font.weight: Font.DemiBold
            text: vault.selected ? vault.selected.name : ""
        }
        VaultUi.Action { text: vault.t(page.picking ? "cancel" : "changeModel"); onClicked: page.picking = !page.picking }
    }
    VaultUi.Scroller {
        id: candidates
        visible: page.picking && !!vault.selected
        ColumnLayout {
            width: candidates.availableWidth
            Repeater {
                model: vault.library
                VaultUi.Action {
                    required property var modelData
                    text: modelData.name
                    selected: vault.selectedId === modelData.id
                    Layout.fillWidth: true
                    onClicked: { vault.chooseModel(modelData.id); page.picking = false }
                }
            }
        }
    }
    VaultUi.Scroller {
        id: content
        visible: !page.picking
        ColumnLayout {
            width: content.availableWidth
            spacing: 10
            VaultUi.Hint {
                visible: !!vault.selected && (vault.loadingOptions || !!vault.optionsError || !vault.options.adapters_supported)
                Layout.fillWidth: true
                text: vault.loadingOptions ? vault.t("readingOptions") : vault.optionsError || vault.options.adapters_reason || vault.t("unsupported")
            }
            VaultUi.Action { visible: !!vault.optionsError; text: vault.t("retry"); onClicked: vault.loadOptions() }
            ColumnLayout {
                visible: !!vault.selected && !vault.loadingOptions && !!vault.options.adapters_supported
                Layout.fillWidth: true
                spacing: 9
                VaultUi.Section { text: vault.t("savedAddons") }
                VaultUi.Hint { visible: !(vault.options.adapters || []).length; text: vault.t("noSaved") }
                Repeater {
                    model: vault.options.adapters || []
                    VaultUi.ListRow {
                        required property var modelData
                        title: modelData.name || modelData.id
                        detail: modelData.verified === false ? vault.t("verifyAgain") : modelData.selected ? vault.t("attached") : vault.t("saved")
                        VaultUi.Action {
                            enabled: !vault.working && (modelData.selected || modelData.verified !== false)
                            text: vault.t(modelData.selected ? "detach" : "attach")
                            onClicked: vault.act(["use-adapter", vault.selectedId, modelData.selected ? "--none" : modelData.id], vault.t("updating"))
                        }
                    }
                }
                VaultUi.Rule {}
                VaultUi.Section { text: vault.t("hubAddons") }
                RowLayout {
                    Layout.fillWidth: true
                    VaultUi.Search {
                        Layout.fillWidth: true
                        text: vault.addonText
                        placeholderText: vault.t("adapterQuery")
                        Accessible.name: placeholderText
                        onTextEdited: { vault.addonText = text; vault.browsed = false; vault.addonResults = []; vault.addonError = "" }
                        onAccepted: vault.browseAddons()
                    }
                    VaultUi.Action { text: vault.t("search"); primary: true; onClicked: vault.browseAddons() }
                }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    visible: vault.loadingAddons || !!vault.addonError || (vault.browsed && !vault.addonResults.length)
                    text: vault.loadingAddons ? vault.t("searching") : vault.addonError || vault.t("noAddons")
                }
                Repeater {
                    model: vault.addonResults
                    ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 0
                        VaultUi.ListRow {
                            title: modelData.name || modelData.repo
                            detail: [modelData.repo, modelData.file].filter(Boolean).join("  /  ")
                            VaultUi.Action {
                                text: vault.t("download")
                                enabled: !vault.working
                                onClicked: vault.act(["add-adapter", vault.selectedId].concat(vault.assetArgs(modelData)), vault.t("downloading").arg(modelData.name || modelData.repo))
                            }
                        }
                        VaultUi.Rule {}
                    }
                }
            }
        }
    }
}
