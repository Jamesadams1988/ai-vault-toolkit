import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import qs.Commons as Commons

ColumnLayout {
    id: page
    required property var vault
    spacing: 12

    VaultUi.Heading { text: vault.t("findHeading") }
    RowLayout {
        Layout.fillWidth: true
        VaultUi.Search {
            Layout.fillWidth: true
            text: vault.findText
            placeholderText: vault.t(vault.source === "hub" ? "hubSearch" : "catalogSearch")
            Accessible.name: placeholderText
            onTextEdited: vault.editFind(text)
            onAccepted: vault.search()
        }
        VaultUi.Action {
            visible: vault.source === "hub"
            text: vault.t("search")
            primary: true
            onClicked: vault.search()
        }
    }
    Flow {
        Layout.fillWidth: true
        spacing: 6
        VaultUi.Action { text: vault.t("catalog"); selected: vault.source === "catalog"; onClicked: vault.selectSource("catalog") }
        VaultUi.Action { text: "Hugging Face"; selected: vault.source === "hub"; onClicked: vault.selectSource("hub") }
        Controls.CheckBox {
            id: largerChoice
            text: vault.t("larger")
            checked: vault.larger
            leftPadding: 8
            spacing: 8
            implicitHeight: 32
            indicator: Rectangle {
                width: 16; height: 16; x: largerChoice.leftPadding; y: (parent.height - height) / 2; radius: 3
                color: largerChoice.checked ? Commons.Color.accent : "transparent"
                border.color: largerChoice.visualFocus || largerChoice.checked ? Commons.Color.accent : Qt.alpha(Commons.Color.popups.text, 0.5)
                VaultUi.Label { anchors.centerIn: parent; visible: largerChoice.checked; color: Commons.Color.background; text: "✓"; font.pixelSize: 12 }
            }
            contentItem: VaultUi.Label { text: largerChoice.text; leftPadding: 24; font.pixelSize: 13 }
            onToggled: { vault.larger = checked; vault.search() }
        }
    }
    VaultUi.Action {
        visible: vault.larger && !(vault.source === "hub" && vault.findText.toLowerCase() === "strata")
        text: vault.t("findStrata")
        onClicked: vault.findStrata()
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 3
        VaultUi.Section { Layout.fillWidth: true; text: vault.t(vault.larger ? "allResults" : "fitResults") }
        VaultUi.Hint { visible: !vault.finding && vault.results.length > 0; text: String(vault.results.length) }
    }
    VaultUi.Rule {}
    VaultUi.Hint { visible: vault.finding; text: vault.t("searching") }
    VaultUi.Hint {
        visible: !vault.finding && vault.results.length === 0
        Layout.fillWidth: true
        text: vault.findError || (!vault.findSubmitted ? vault.t("pressSearch") : vault.t("noResults"))
    }
    VaultUi.Action { visible: !!vault.findError && !vault.finding; text: vault.t("retry"); onClicked: vault.search() }
    VaultUi.Scroller {
        id: list
        ColumnLayout {
            width: list.availableWidth
            spacing: 0
            Repeater {
                model: vault.finding ? [] : vault.results
                delegate: ColumnLayout {
                    required property var modelData
                    readonly property var entry: modelData
                    Layout.fillWidth: true
                    spacing: 3
                    VaultUi.ListRow {
                        Layout.topMargin: 3
                        Layout.bottomMargin: 3
                        title: entry.name || entry.id || entry.repo
                        detail: [vault.kind(entry.kind), vault.size(entry.bytes), entry.fit_label].filter(Boolean).join("  ·  ")
                        note: vault.source === "hub" ? [entry.repo, entry.file].filter(Boolean).join("  /  ") : (vault.larger || entry.downloadable === false ? entry.reason || "" : "")
                        VaultUi.Action {
                            text: vault.t(entry.ready ? "manage" : entry.downloadable === false ? "unavailable" : "download")
                            enabled: entry.ready || (!vault.working && entry.downloadable !== false)
                            onClicked: entry.ready ? vault.manage(entry.id) : vault.download(entry)
                        }
                    }
                    VaultUi.Rule {}
                }
            }
        }
    }
}
