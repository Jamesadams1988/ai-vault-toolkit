import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

Rectangle {
    id: surface
    required property var vault
    color: Theme.bg
    radius: 9
    clip: true
    property var sections: [["capacity", "Capacity"], ["live", "Live"], ["find", "Find"], ["library", "My models"], ["addons", "Add-ons"], ["settings", "Settings"]]
    readonly property bool narrow: width < 930
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.compact ? 8 : 13
        spacing: Theme.compact ? 6 : 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            VaultUi.Section {
                text: "AV"
                color: Theme.amber
                font.bold: true
                font.pixelSize: 23
            }
            Rectangle {
                width: 1
                height: 22
                color: Theme.line
            }
            VaultUi.Section {
                text: "AI VAULT"
                font.letterSpacing: 1.2
                font.pixelSize: 16
            }
            VaultUi.Hint {
                visible: surface.width > 1090 && !vault.compactPanel
                text: "LOCAL AI"
                font.pixelSize: 10
                font.letterSpacing: 1.3
            }
            Item {
                Layout.fillWidth: true
            }
            Loader {
                active: !surface.narrow && !vault.compactPanel
                visible: active
                sourceComponent: navigation
            }
            VaultUi.Action {
                text: vault.compactPanel ? "Dashboard" : "Compact"
                quiet: true
                onClicked: vault.compactPanel = !vault.compactPanel
            }
            VaultUi.Action {
                text: "×"
                Accessible.name: "Close"
                implicitWidth: 30
                quiet: true
                onClicked: vault.close()
            }
        }
        Loader {
            Layout.fillWidth: true
            visible: active
            active: surface.narrow && !vault.compactPanel
            sourceComponent: navigation
        }
        VaultUi.Rule {}
        ColumnLayout {
            visible: vault.compactPanel
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 7
            VaultUi.Heading {
                text: vault.gib((vault.inventory.capacity || {}).available_mib) + " available"
                font.pixelSize: 23
            }
            VaultUi.Hint {
                text: vault.poolTitle() + " memory  ·  " + vault.runningModels.length + " running"
            }
            CapacityGauge {
                vault: surface.vault
                compact: true
                showLegend: false
                Layout.fillWidth: true
                Layout.preferredHeight: 54
            }
            VaultUi.Scroller {
                id: miniScroll
                ColumnLayout {
                    width: miniScroll.availableWidth
                    VaultUi.Hint {
                        visible: !vault.runningModels.length
                        text: "No models running."
                    }
                    Repeater {
                        model: vault.runningModels
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Rectangle {
                                width: 8
                                height: 8
                                radius: 4
                                color: vault.modelColor(modelData.model)
                            }
                            VaultUi.Label {
                                Layout.fillWidth: true
                                text: modelData.id
                            }
                            VaultUi.Action {
                                text: "Inspect"
                                onClicked: {
                                    vault.go("live");
                                    liveView.inspected = modelData.id;
                                }
                            }
                        }
                    }
                }
            }
            VaultUi.Action {
                primary: true
                text: "Manage capacity"
                onClicked: vault.go("capacity")
            }
        }
        StackLayout {
            id: pages
            onCurrentIndexChanged: if (Theme.motion)
                transition.restart()
            NumberAnimation {
                id: transition
                target: pages
                property: "opacity"
                from: 0.7
                to: 1
                duration: 150
                easing.type: Easing.OutCubic
            }
            visible: !vault.compactPanel
            Layout.fillHeight: true
            Layout.fillWidth: true
            currentIndex: Math.max(0, surface.sections.findIndex(s => s[0] === vault.page))
            CapacityPage {
                vault: surface.vault
                onInspectInstance: instanceId => {
                    surface.vault.go("live");
                    liveView.inspected = instanceId;
                }
            }
            LivePage {
                id: liveView
                vault: surface.vault
            }
            FindPage {
                vault: surface.vault
            }
            LibraryPage {
                vault: surface.vault
            }
            AddonsPage {
                vault: surface.vault
            }
            AppearancePage {
                vault: surface.vault
            }
        }
        Rectangle {
            Layout.fillWidth: true
            visible: !!(vault.activity || vault.feedback || vault.statusError)
            implicitHeight: notice.implicitHeight + 10
            radius: 6
            color: Theme.raised
            border.color: vault.statusError ? Theme.red : Theme.line
            RowLayout {
                id: notice
                anchors.fill: parent
                anchors.margins: 5
                VaultUi.Label {
                    Layout.fillWidth: true
                    maximumLineCount: 3
                    elide: Text.ElideMiddle
                    text: vault.statusError || vault.activity || vault.feedback
                    font.pixelSize: 12
                }
                VaultUi.Action {
                    text: vault.statusError ? "Retry" : "Dismiss"
                    visible: !!(vault.statusError || vault.feedback)
                    quiet: true
                    onClicked: {
                        if (vault.statusError)
                            vault.refresh();
                        else
                            vault.feedback = "";
                    }
                }
            }
        }
        RowLayout {
            visible: !vault.compactPanel && surface.width > 520
            Layout.fillWidth: true
            Rectangle {
                width: 6
                height: 6
                radius: 3
                color: vault.statusError ? Theme.red : !vault.inventory.capacity ? Theme.muted : Theme.cyan
            }
            VaultUi.Hint {
                text: vault.statusError ? (vault.inventory.sampled_at ? "Last successful reading  " + Qt.formatTime(new Date(vault.inventory.sampled_at * 1000), "hh:mm:ss") : "Controller unavailable") : !vault.inventory.capacity ? "Connecting…" : (vault.inventory.hardware || {}).device_name || vault.poolTitle()
                Layout.fillWidth: true
                maximumLineCount: 1
                elide: Text.ElideRight
            }
            VaultUi.Hint {
                text: "Protected   " + vault.gib((vault.inventory.capacity || {}).reserve_mib) + "     ·     Available   " + vault.gib((vault.inventory.capacity || {}).available_mib)
            }
        }
    }
    Component {
        id: navigation
        Flow {
            id: tabs
            spacing: 3
            Repeater {
                model: surface.sections
                Controls.Button {
                    id: nav
                    required property var modelData
                    property bool active: surface.vault.page === modelData[0]
                    text: modelData[1]
                    Accessible.name: text
                    implicitWidth: tabRow.implicitWidth + 16
                    implicitHeight: 34
                    padding: 0
                    hoverEnabled: true
                    contentItem: Item {
                        Row {
                            id: tabRow
                            anchors.centerIn: parent
                            spacing: 6
                            NavGlyph {
                                symbol: nav.modelData[0]
                                ink: nav.active ? Theme.accent : Theme.muted
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            VaultUi.Section {
                                text: nav.text
                                color: nav.active ? Theme.accent : Theme.text
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                    background: Rectangle {
                        radius: 6
                        color: nav.active ? Qt.alpha(Theme.accent, 0.11 + Theme.glow * 0.08) : nav.hovered ? Theme.raised : "transparent"
                        border.width: nav.active || nav.visualFocus ? 1 : 0
                        border.color: Theme.accent
                    }
                    onClicked: surface.vault.go(modelData[0])
                }
            }
        }
    }
}
