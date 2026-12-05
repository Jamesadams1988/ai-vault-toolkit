import QtQuick
import QtQuick.Layouts
import "style"

Item {
    id: frame
    required property var vault
    implicitHeight: width * .49
    clip: true
    Rectangle {
        anchors.fill: parent
        color: Theme.bg
        border.color: Theme.line
        radius: 5
    }
    Item {
        id: mini
        width: 1250
        height: Math.max(550, (frame.height - 4) / (width > 0 ? Math.max(.01, (frame.width - 4) / width) : 1))
        x: 2
        y: 2
        scale: Math.max(.01, (frame.width - 4) / width)
        transformOrigin: Item.TopLeft
        enabled: false
        ColumnLayout {
            anchors.fill: parent
            spacing: 5
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 34
                color: Theme.raised
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 18
                    VaultUi.Label {
                        text: "AV"
                        font.bold: true
                        color: Theme.amber
                    }
                    VaultUi.Section {
                        text: "AI VAULT"
                        Layout.fillWidth: true
                    }
                    Repeater {
                        model: [["capacity", "Capacity"], ["live", "Live"], ["find", "Find"], ["library", "My models"], ["addons", "Add-ons"], ["settings", "Settings"]]
                        Row {
                            required property var modelData
                            spacing: 6
                            NavGlyph {
                                symbol: modelData[0]
                                ink: modelData[0] === "live" ? Theme.accent : Theme.muted
                            }
                            VaultUi.Label {
                                text: modelData[1]
                                color: modelData[0] === "live" ? Theme.accent : Theme.text
                            }
                        }
                    }
                }
            }
            LivePage {
                vault: frame.vault
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }
    }
    Accessible.role: Accessible.Graphic
    Accessible.name: "Preview of your Live dashboard"
}
