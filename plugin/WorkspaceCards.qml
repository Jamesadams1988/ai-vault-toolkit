import QtQuick
import QtQuick.Layouts
import "ModelFormat.js" as Format
import "style"

CapacityCard {
    id: card
    required property var vault
    readonly property var groups: vault.inventory.workspaces || []
    readonly property var rows: vault.runningModels
    readonly property var current: groups.find(g => (g.instances || []).length === rows.length && rows.length && g.instances.every(r => isRunning(r))) || null
    property string opened: ""
    property string removing: ""
    property var names: []
    title: "Current workspace"
    icon: "addons"
    subtitle: rows.length + (rows.length === 1 ? " instance" : " instances")
    onGroupsChanged: syncNames()
    Component.onCompleted: syncNames()
    function syncNames() {
        const next = groups.map(g => g.name)
        if (JSON.stringify(next) !== JSON.stringify(names)) names = next
        if (!next.includes(opened)) opened = ""
        if (!next.includes(removing)) removing = ""
    }
    function isRunning(saved) {
        return rows.some(active => active.id === saved.id && active.model === saved.model &&
            active.harness === saved.engine && active.profile?.id === saved.profile &&
            (saved.gpu === undefined || active.gpu === saved.gpu))
    }
    function modelFor(id) { return (vault.inventory.models || []).find(m => m.id === id) || {} }
    function apply(operation, name) {
        vault.act(["workspace", operation, "--", name], "Updating workspace…")
    }
    VaultUi.Label {
        Layout.fillWidth: true
        text: card.current ? card.current.name : card.rows.length ? "Unsaved workspace" : "No running models"
        font.bold: true; font.pixelSize: 15
    }
    VaultUi.Hint {
        Layout.fillWidth: true; visible: card.rows.length > 0
        text: {
            const sessions = card.rows.map(r => r.sessions ?? r.profile?.sessions).filter(s => typeof s === "number" && s > 0)
            const engines = [...new Set(card.rows.map(r => r.harness).filter(Boolean))]
            const budget = card.vault.inventory.capacity?.budget_mib
            return [sessions.length ? sessions.reduce((a,b) => a+b, 0) + " configured sessions" : "",
                typeof budget === "number" ? card.vault.formatMemory(budget) + " in model budgets" : "",
                engines.map(e => e === "llama" ? "llama.cpp" : e).join(" + ")].filter(Boolean).join("  ·  ")
        }
    }
    RowLayout {
        Layout.fillWidth: true; spacing: 5
        VaultUi.Search {
            id: nameField; Layout.fillWidth: true; Layout.minimumWidth: 0
            placeholderText: "Workspace name"; maximumLength: 80; Accessible.name: placeholderText
            onAccepted: if (saveButton.enabled) saveButton.clicked()
        }
        VaultUi.Action {
            id: saveButton
            text: card.names.includes(nameField.text.trim()) ? "Update workspace" : "Save workspace"
            enabled: !!nameField.text.trim() && card.rows.length > 0 && !vault.working
            onClicked: { card.apply("save", nameField.text.trim()); card.opened = nameField.text.trim() }
        }
    }
    Repeater {
        model: card.names
        Item {
            id: item
            required property string modelData
            required property int index
            readonly property var group: card.groups.find(g => g.name === modelData) || {}
            readonly property var members: group.instances || []
            readonly property bool open: card.opened === modelData
            implicitHeight: listing.implicitHeight + 14
            Layout.fillWidth: true
            Surface { anchors.fill: parent; tint: item.open ? Theme.violet : Theme.line; neutral: !item.open; radius: 7 }
            ColumnLayout {
                id: listing
                anchors { top: parent.top; left: parent.left; right: parent.right; margins: 7 }
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true; spacing: 3
                    VaultUi.Section { Layout.fillWidth: true; text: item.modelData; wrapMode: Text.Wrap }
                    VaultUi.Action {
                        text: "↑"; quiet: true; implicitWidth: 26; implicitHeight: 25
                        Accessible.name: "Move " + item.modelData + " up"
                        enabled: item.index > 0 && !vault.working
                        onClicked: card.apply("move-up",item.modelData)
                    }
                    VaultUi.Action {
                        text: "↓"; quiet: true; implicitWidth: 26; implicitHeight: 25
                        Accessible.name: "Move " + item.modelData + " down"
                        enabled: item.index < card.names.length-1 && !vault.working
                        onClicked: card.apply("move-down",item.modelData)
                    }
                }
                VaultUi.Hint {
                    Layout.fillWidth: true
                    text: item.members.length + (item.members.length === 1 ? " saved instance" : " saved instances") +
                        "  ·  " + item.members.filter(r => card.isRunning(r)).length + " running"
                }
                Flow {
                    Layout.fillWidth: true; spacing: 4
                    VaultUi.Action {
                        text: item.open ? "Close details" : "Open workspace"
                        implicitHeight: 26; selected: item.open
                        onClicked: card.opened = item.open ? "" : item.modelData
                    }
                    VaultUi.Action {
                        text: "Launch workspace"; implicitHeight: 26
                        enabled: !vault.working && item.members.some(r => !card.isRunning(r))
                        onClicked: card.apply("restore", item.modelData)
                    }
                }
                Repeater {
                    model: item.open ? item.members : []
                    ColumnLayout {
                        id: member
                        required property var modelData
                        readonly property var definition: card.modelFor(modelData.model)
                        readonly property var recipe: (definition.load_profiles || []).find(p => p.engine === modelData.engine && p.profile?.id === modelData.profile)?.profile || {}
                        spacing: 2; Layout.fillWidth: true
                        VaultUi.Rule {}
                        VaultUi.Label {
                            Layout.fillWidth: true; font.pixelSize: 12
                            color: vault.modelColor(member.modelData.model)
                            text: member.definition.name || member.modelData.model
                        }
                        VaultUi.Hint {
                            Layout.fillWidth: true; font.pixelSize: 11
                            text: [member.modelData.id, member.modelData.engine, card.isRunning(member.modelData) ? "Running" : "Stopped",
                                member.recipe.sessions ? Format.sessionFacts(member.recipe,member.definition.kind) : member.modelData.profile].filter(Boolean).join("  ·  ")
                        }
                    }
                }
                VaultUi.Action {
                    visible: item.open; text: card.removing === item.modelData ? "Confirm removal" : "Remove"; quiet: true
                    enabled: !vault.working; implicitHeight: 24
                    onClicked: {
                        if (card.removing === item.modelData) { card.apply("delete",item.modelData); card.removing = "" }
                        else card.removing = item.modelData
                    }
                }
            }
        }
    }
}
