import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

Item {
    id: row
    required property var vault
    required property var entry
    required property string name
    required property string kind
    readonly property color tint: vault.modelColor(entry.model)
    readonly property var cap: vault.inventory.capacity || {}
    readonly property var band: (cap.bands || []).find(b => b.instance === entry.id)
    readonly property var profile: entry.profile || {}
    readonly property var model: (vault.inventory.models || []).find(m => m.id === entry.model) || {}
    readonly property var recipe: (model.load_profiles || []).find(c => c.engine === entry.harness && c.profile?.id === profile.id) || {}
    readonly property var usage: entry.usage || {}
    readonly property bool textModel: kind === "text" || kind === "computer-use"
    readonly property string sessions: Format.sessionFacts(Object.assign({}, profile, {
        context: entry.context || profile.context, sessions: entry.sessions || profile.sessions
    }), kind)
    readonly property bool generating: usage.active_requests > 0
    implicitHeight: contents.implicitHeight + 12
    Layout.fillWidth: true

    Surface { anchors.fill: parent; radius: 6; tint: row.tint; emphasis: .44; neutral: false }
    ColumnLayout {
        id: contents
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
        spacing: 2
        RowLayout {
            Layout.fillWidth: true
            Rectangle { implicitWidth: 7; implicitHeight: 7; radius: 4; color: row.entry.ready ? row.tint : Theme.amber }
            VaultUi.Section {
                Layout.fillWidth: true
                text: row.name
                wrapMode: Text.Wrap
                font.pixelSize: 14
            }
        }
        VaultUi.Hint {
            Layout.fillWidth: true; font.pixelSize: 11
            text: [row.entry.id, row.generating ? "Generating" : row.entry.ready ? "Ready" : "Starting",row.sessions].filter(Boolean).join("  ·  ")
        }
        VaultUi.Hint {
            Layout.fillWidth: true; font.pixelSize: 11
            text: [row.vault.formatMemory(row.band?.mib) + (row.cap.pool === "gpu" ? " VRAM budget" : " memory budget"),
                row.textModel ? (row.generating && row.usage.decode_tps > 0 ? Format.number(row.usage.decode_tps, "tok/s now", 1) : Format.measuredSpeed(row.recipe.profile || row.profile, row.recipe.measurement)) : Format.testedDuration(row.recipe.profile || row.profile, row.recipe.measurement)].filter(Boolean).join("  ·  ")
        }
        Flow {
            Layout.fillWidth: true; spacing: 5
            VaultUi.Action {
                visible: row.entry.ready && !!row.entry.harness
                text: Format.openLabel(row.entry.harness); glyph: "external"; implicitHeight: 24
                leftPadding: 6; rightPadding: 6; enabled: !row.vault.working
                onClicked: row.vault.act(["open",row.entry.harness,"--instance",row.entry.id],"Opening " + row.name + "…")
            }
            VaultUi.Action {
                text: "Unload"; glyph: "stop"; implicitHeight: 24; leftPadding: 6; rightPadding: 6
                enabled: !row.vault.working
                onClicked: row.vault.act(["stop","--instance",row.entry.id],"Unloading " + row.entry.id + "…")
            }
        }
    }
}
