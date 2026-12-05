import QtQuick
import QtQuick.Layouts
import "style"

ModelUi.Panel {
    id: card
    required property string name
    required property string kind
    required property string leftValue
    required property string leftLabel
    required property string rightValue
    required property string rightLabel
    property string badge: ""
    padding: 11
    Layout.preferredWidth: 1
    Layout.fillHeight: true

    ColumnLayout {
        anchors.fill: parent
        spacing: 10
        GridLayout {
            columns: card.width >= 152 ? 2 : 1
            Layout.fillWidth: true
            columnSpacing: 8
            ModelUi.Badge {
                visible: !!card.badge
                label: card.badge
                tint: card.tint
                diameter: 44
            }
            NavGlyph {
                visible: !card.badge
                symbol: "file"
                ink: card.tint
                implicitWidth: 40
                implicitHeight: 44
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                VaultUi.Section {
                    text: card.name
                    Layout.fillWidth: true
                    font.pixelSize: 17
                    maximumLineCount: 2
                    elide: Text.ElideMiddle
                }
                VaultUi.Hint {
                    text: card.kind
                }
            }
        }
        VaultUi.Rule {}
        GridLayout {
            Layout.fillWidth: true
            columns: card.width >= 152 ? 2 : 1
            columnSpacing: 7
            ColumnLayout {
                spacing: 1
                Layout.fillWidth: true
                VaultUi.Section {
                    text: card.leftValue
                    Layout.fillWidth: true
                    wrapMode: Text.WrapAnywhere
                }
                VaultUi.Hint {
                    text: card.leftLabel
                }
            }
            ColumnLayout {
                spacing: 1
                Layout.fillWidth: true
                VaultUi.Section {
                    text: card.rightValue
                    Layout.fillWidth: true
                    wrapMode: Text.WrapAnywhere
                }
                VaultUi.Hint {
                    text: card.rightLabel
                }
            }
        }
    }
}
