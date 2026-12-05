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
    readonly property color tint:vault.modelColor(entry.model)
    readonly property var budget:(vault.inventory.capacity.bands || []).find(b=>b.instance===entry.id)
    readonly property bool generating:(entry.usage || {}).active_requests>0
    readonly property bool slim:width<380
    implicitHeight:Theme.compact?49:56
    Layout.fillWidth:true
    Surface {anchors.fill:parent;radius:7;tint:row.tint;emphasis:0.78;neutral:false}
    RowLayout {
        anchors.fill:parent;anchors.leftMargin:9;anchors.rightMargin:8;spacing:row.slim?5:8
        ModelUi.Badge {label:Format.badge(row.name,row.kind);tint:row.tint;diameter:row.slim?32:37}
        ColumnLayout {
            Layout.fillWidth:true; Layout.minimumWidth:40; spacing:1
            VaultUi.Label {Layout.fillWidth:true;text:row.name;font.pixelSize:row.slim?13:15;font.bold:true;maximumLineCount:1;elide:Text.ElideRight}
            RowLayout {
                spacing:5;Layout.fillWidth:true
                Rectangle {implicitWidth:7;implicitHeight:7;radius:4;color:row.generating?Theme.cyan:row.entry.ready?"#9bdd7a":Theme.amber}
                VaultUi.Hint {text:row.generating?"Generating":row.entry.ready?"Ready":"Starting";font.pixelSize:12;color:Theme.text}
            }
        }
        Rectangle {visible:!row.slim;width:1;height:27;color:Theme.line}
        Column {
            visible:!row.slim; spacing:0
            VaultUi.Hint {text:"Budget";font.pixelSize:10}
            VaultUi.Section {text:row.vault.formatMemory(row.budget?row.budget.mib:null);font.pixelSize:13}
        }
        VaultUi.Action {
            visible:row.entry.ready && !!row.entry.harness
            text:"Open app";selected:true;enabled:!row.vault.working
            leftPadding:row.slim?6:8;rightPadding:leftPadding;implicitHeight:27
            onClicked:row.vault.act(["open",row.entry.harness,"--instance",row.entry.id],"Opening instance…")
        }
        VaultUi.Action {
            text:"Unload";enabled:!row.vault.working
            leftPadding:row.slim?6:8;rightPadding:leftPadding;implicitHeight:27
            onClicked:row.vault.act(["stop","--instance",row.entry.id],"Unloading "+row.entry.id+"…")
        }
    }
}
