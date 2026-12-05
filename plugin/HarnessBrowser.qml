import QtQuick
import QtQuick.Layouts
import "style"

ColumnLayout {
    id: browser
    required property var vault
    property bool installedOnly: false
    property string selection: ""
    readonly property var rows: vault.harnessDirectory.filter(h => (!installedOnly || h.installed) &&
        (h.name + " " + h.role + " " + h.description).toLowerCase().includes(query.text.trim().toLowerCase()))
    readonly property var current: rows.find(h => h.id === selection) || rows[0] || null
    Layout.fillWidth: true
    RowLayout {
        Layout.fillWidth: true
        VaultUi.Search { id: query; placeholderText: "Search harnesses"; Layout.fillWidth: true }
        VaultUi.Action { text: "All harnesses"; selected: !browser.installedOnly; onClicked: browser.installedOnly = false }
        VaultUi.Action { text: "Installed only"; selected: browser.installedOnly; onClicked: browser.installedOnly = true }
    }
    VaultUi.Hint {
        visible: !browser.rows.length; Layout.fillWidth: true
        text: browser.vault.harnessError || (browser.vault.harnessDirectory.length ? "No matching harness." : "Reading the harness directory…")
    }
    GridLayout {
        visible: !!browser.current
        Layout.fillWidth: true
        columns: browser.width >= 620 ? 2 : 1
        columnSpacing: 10; rowSpacing: 8
        PaneOrder { scope:"settings.harnesses"; panes:[directory,inspector]; titles:["Directory","Harness details"] }
        VaultUi.Scroller {
            id: directory
            Layout.alignment: Qt.AlignTop; Layout.preferredWidth: 1; Layout.preferredHeight: browser.width >= 620 ? 430 : 152
            ColumnLayout {
                width: directory.availableWidth
                spacing: 3
                Repeater {
                    model: browser.rows
                    VaultUi.Action {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 30
                        text: modelData.name
                        selected: modelData.id === browser.current?.id
                        onClicked: browser.selection = modelData.id
                        tint: modelData.installed ? Theme.cyan : Theme.amber
                    }
                }
            }
        }
        ColumnLayout {
            id: inspector
            readonly property var item: browser.current || {}
            Layout.fillWidth: true; Layout.preferredWidth: 2.6; Layout.alignment: Qt.AlignTop
            spacing: 6
            GridLayout {
                Layout.fillWidth: true
                columns: inspector.width >= 520 ? 2 : 1; columnSpacing: 15; rowSpacing: 5
                ColumnLayout {
                    Layout.fillWidth: true; Layout.preferredWidth: 1.15; spacing: 3
                    Rectangle {
                        Layout.fillWidth:true
                        implicitHeight: art.status === Image.Ready && art.implicitWidth > 0 ? Math.max(115, Math.min(300, width * art.implicitHeight / art.implicitWidth)) : Math.min(205, width * .62)
                        color: "#111a23"; radius:6; border.color:Theme.line
                        clip: true
                        Canvas {
                            id: fallback
                            anchors.fill:parent
                            visible: art.status !== Image.Ready
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onPaint: {
                                const c = getContext("2d")
                                c.reset()
                                const w = width, h = height
                                const g = c.createLinearGradient(0,h,w,0)
                                g.addColorStop(0,"#101824"); g.addColorStop(1,"#253349")
                                c.fillStyle = g; c.fillRect(0,0,w,h)
                                c.strokeStyle = "#41506a"; c.lineWidth = 1
                                for (let x=0; x<w; x+=18) { c.beginPath();c.moveTo(x,0);c.lineTo(x,h);c.stroke() }
                                for (let y=0; y<h; y+=18) { c.beginPath();c.moveTo(0,y);c.lineTo(w,y);c.stroke() }
                                for(let i=0;i<3;i++) {
                                    const x=w*.52+i*4,y=h*(.23+i*.17),rw=w*.29,rh=h*.14
                                    c.fillStyle="#131c29";c.fillRect(x,y,rw,rh)
                                    c.strokeStyle=["#be8df1","#37d9d4","#edbe70"][i]; c.strokeRect(x,y,rw,rh)
                                    c.fillStyle=c.strokeStyle;c.fillRect(x+7,y+rh*.44,rw*.25,2)
                                }
                            }
                        }
                        VaultUi.Label {
                            visible: fallback.visible; x:12; anchors.verticalCenter:parent.verticalCenter
                            width:parent.width*.47; text:inspector.item.name || ""; color:"#eef4fb"; font.pixelSize:22; font.bold:true
                        }
                        Image {
                            id: art; anchors.fill:parent; anchors.margins:2
                            source: browser.visible ? inspector.item.image || "" : ""
                            asynchronous:true; fillMode:Image.PreserveAspectFit; sourceSize.width:900
                            Accessible.name: inspector.item.image_label || ""
                        }
                    }
                    VaultUi.Hint {
                        Layout.fillWidth: true; font.pixelSize: 10
                        text: art.status === Image.Ready ? inspector.item.image_label || "Project preview" :
                            art.status === Image.Loading ? "Loading publisher preview…" : "Publisher preview unavailable"
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignVCenter; spacing: 6
                    VaultUi.Heading { Layout.fillWidth:true; text:inspector.item.name || ""; font.pixelSize:21 }
                    VaultUi.Hint { Layout.fillWidth:true; color:Theme.cyan; text:[inspector.item.role, inspector.item.installed ? "Installed" : "Available to install", inspector.item.integrated ? "Vault integration" : "External tool"].filter(Boolean).join("   ·   ") }
                    VaultUi.Label { Layout.fillWidth:true; text:inspector.item.description || "" }
                }
            }
            GridLayout {
                Layout.fillWidth:true; columns:width < 320 ? 1 : 2; uniformCellWidths:true
                Repeater {
                    model:[["Pros",inspector.item.strength || "",Theme.cyan],["Cons",inspector.item.tradeoff || "",Theme.amber]]
                    SettingsBox {
                        id: pro
                        required property var modelData
                        Layout.fillWidth:true; Layout.alignment:Qt.AlignTop
                        VaultUi.Section { text:pro.modelData[0]; color:pro.modelData[2] }
                        VaultUi.Hint { text:pro.modelData[1]; Layout.fillWidth:true }
                    }
                }
            }
            VaultUi.Section { text:"User reports" }
            VaultUi.Hint { Layout.fillWidth:true; text:inspector.item.review || "No firsthand report is featured for this harness." }
            VaultUi.Action { text:"Read the original report"; visible:!!inspector.item.discussion; glyph:"external"; onClicked:Qt.openUrlExternally(inspector.item.discussion) }
            Flow {
                Layout.fillWidth:true; spacing:6
                VaultUi.Action {
                    visible:!inspector.item.installed && !!inspector.item.guide
                    text:inspector.item.package ? "Install " + inspector.item.name : "Open install guide"
                    primary:true; glyph:"download"; enabled:!browser.vault.working
                    onClicked:browser.vault.act(["install-harness",inspector.item.id],"Opening installation…")
                }
                VaultUi.Action { text:"Project"; glyph:"external"; visible:!!inspector.item.url; onClicked:Qt.openUrlExternally(inspector.item.url) }
                VaultUi.Action { text:"Refresh status"; onClicked:browser.vault.readSettings() }
            }
        }
    }
}
