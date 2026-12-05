import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelFormat.js" as Format

Rectangle {
    id: surface
    required property var vault
    color: Theme.bg
    radius: 9
    clip: true
    property var sections: [["capacity", "Capacity"], ["live", "Live"], ["find", "Find"], ["library", "My models"], ["addons", "Add-ons"], ["settings", "Settings"]]
    readonly property var pageFiles: ["CapacityPage.qml", "LivePage.qml", "FindPage.qml", "LibraryPage.qml", "AddonsPage.qml", "AppearancePage.qml"]
    property string pendingInspection: ""
    function inspectWhenReady(page) {
        if (page && pendingInspection) {
            page.inspected = pendingInspection
            pendingInspection = ""
        }
    }
    function inspectLive(instanceId) {
        pendingInspection = instanceId
        vault.go("live")
        const loader = pageLoaders.itemAt(1)
        if (loader) inspectWhenReady(loader.item)
    }
    readonly property bool narrow: width < 930
    gradient: Gradient {
        GradientStop {position:0; color:Theme.light?"#e1e8ee":"#12181f"}
        GradientStop {position:0.38; color:Theme.bg}
        GradientStop {position:1; color:Theme.light?"#e7ecf0":"#0b1119"}
    }
    component Mark: VaultUi.Label {
        text: "AV"; color: Theme.amber
        font.pixelSize: 25; font.weight: Font.Bold; font.letterSpacing:-1.3
    }
    component Divider: Rectangle { width:1; height:16; color:Theme.line; Layout.alignment:Qt.AlignVCenter }
    component IconButton: Controls.Button {
        id: control
        required property string glyph
        implicitWidth:28;implicitHeight:28;padding:0
        Accessible.name:text
        hoverEnabled:true
        contentItem:Item { NavGlyph {anchors.centerIn:parent; width:17;height:17;symbol:control.glyph;ink:control.hovered?Theme.accent:Theme.muted} }
        background:Surface {visible:control.hovered || control.visualFocus; tint:Theme.accent;radius:5;emphasis:0.45}
        Controls.ToolTip.visible:hovered
        Controls.ToolTip.text:text
    }
    ColumnLayout {
        anchors.fill:parent; spacing:0
        Item {
            Layout.fillWidth:true;implicitHeight:surface.narrow && !vault.compactPanel ? 80 : 42
            Surface {anchors.fill:parent; radius:10; emphasis:0.8}
            ColumnLayout {
                anchors.fill:parent; anchors.leftMargin:surface.narrow?11:20; anchors.rightMargin:10
                spacing:0
                RowLayout {
                    Layout.fillWidth:true;Layout.fillHeight:true;spacing:12
                    Mark {}
                    Divider {height:21}
                    VaultUi.Section {text:"AI VAULT";font.pixelSize:19;font.letterSpacing:0.8;font.weight:Font.DemiBold}
                    VaultUi.Hint {visible:surface.width>1040 && !vault.compactPanel;text:"LOCAL AI FOR OMARCHY";font.pixelSize:11;font.letterSpacing:0.45;Layout.leftMargin:12}
                    Item {Layout.fillWidth:true}
                    Loader {active:!surface.narrow && !vault.compactPanel;visible:active;sourceComponent:navigation}
                    Divider {visible:!surface.narrow && !vault.compactPanel}
                    IconButton {text:vault.compactPanel?"Dashboard":"Compact";glyph:vault.compactPanel?"expand":"compact";onClicked:vault.compactPanel=!vault.compactPanel}
                    IconButton {text:"Close";glyph:"close";visible:vault.compactPanel || surface.narrow;onClicked:vault.close()}
                }
                Loader {Layout.fillWidth:true;Layout.fillHeight:true;visible:active;active:surface.narrow && !vault.compactPanel;sourceComponent:navigation}
            }
        }
        ColumnLayout {
            visible: vault.compactPanel
            Layout.margins:12
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 7
            VaultUi.Heading {
                text: vault.formatMemory((vault.inventory.capacity || {}).available_mib) + " available"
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
                        Item {
                            id: miniRow
                            required property var modelData
                            readonly property var definition: (vault.inventory.models || []).find(m=>m.id===modelData.model) || {}
                            Layout.fillWidth:true;implicitHeight:43
                            Surface {anchors.fill:parent;tint:vault.modelColor(miniRow.modelData.model);radius:6;emphasis:0.7}
                            RowLayout {
                                anchors.fill:parent;anchors.leftMargin:7;anchors.rightMargin:7
                                ModelUi.Badge { label:Format.badge(miniRow.definition.name,miniRow.definition.kind); tint:vault.modelColor(miniRow.modelData.model);diameter:29 }
                                ColumnLayout {
                                    Layout.fillWidth:true;spacing:0
                                    VaultUi.Label {Layout.fillWidth:true;text:miniRow.definition.name || miniRow.modelData.model;maximumLineCount:1;elide:Text.ElideRight;font.weight:Font.DemiBold}
                                    VaultUi.Hint {Layout.fillWidth:true;text:miniRow.modelData.id;maximumLineCount:1;elide:Text.ElideRight;font.pixelSize:10}
                                }
                                VaultUi.Action {text:"Inspect";onClicked:surface.inspectLive(miniRow.modelData.id)}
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
            Layout.topMargin:8
            Layout.leftMargin:8
            Layout.rightMargin:8
            Layout.bottomMargin:7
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
            // Keep visited pages in memory, but compile each independent view on first use.
            Repeater {
                id: pageLoaders
                model: surface.pageFiles
                Loader {
                    id: slot
                    required property int index
                    required property string modelData
                    readonly property bool selected: pages.currentIndex === index
                    function ensurePage() {
                        if (selected && source.toString() === "")
                            setSource(Qt.resolvedUrl(modelData), {vault: surface.vault})
                    }
                    onLoaded: if (index === 1) surface.inspectWhenReady(item)
                    onSelectedChanged: ensurePage()
                    Component.onCompleted: ensurePage()
                    Connections {
                        target:slot.item
                        ignoreUnknownSignals:true
                        function onInspectInstance(instanceId) { surface.inspectLive(instanceId) }
                    }
                }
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
        Item {
            visible:!vault.compactPanel && surface.width>520
            Layout.fillWidth:true;implicitHeight:30
            Surface {anchors.fill:parent;radius:4;halo:false}
            RowLayout {
                anchors.fill:parent;anchors.leftMargin:16;anchors.rightMargin:14;spacing:13
                Mark {font.pixelSize:21}
                VaultUi.Section {text:"AI VAULT";font.pixelSize:12; font.letterSpacing:0.55}
                Divider {}
                VaultUi.Hint {
                    id: deviceName
                    text: vault.statusError?"Controller unavailable":!vault.inventory.capacity?"Connecting…":((vault.inventory.hardware || {}).device_name || vault.poolTitle())+"  ·  "+vault.formatMemory(vault.inventory.capacity.total_mib)
                    wrapMode:Text.NoWrap; maximumLineCount:1; Layout.maximumWidth:surface.width*0.32; Layout.preferredWidth:Math.min(deviceWidth.advanceWidth+3,surface.width*0.32)
                    TextMetrics {id:deviceWidth; font:deviceName.font;text:deviceName.text}
                }
                Divider {visible:surface.width>730}
                VaultUi.Hint {visible:surface.width>730;text:vault.formatMemory((vault.inventory.capacity || {}).budget_mib)+" model budgets"}
                Divider {}
                VaultUi.Hint {text:vault.formatMemory((vault.inventory.capacity || {}).reserve_mib)+" protected"}
                Divider {}
                VaultUi.Hint {text:vault.formatMemory((vault.inventory.capacity || {}).available_mib)+" available"}
                Item {Layout.fillWidth:true}
                Rectangle {width:6;height:6;radius:3;color:vault.statusError?Theme.red:Theme.cyan}
                VaultUi.Hint {text:vault.statusError?"Last reading":!vault.inventory.capacity?"Connecting":"Local controller";font.pixelSize:11}
            }
        }
    }

    Component {
        id: navigation
        Row {
            id: tabs
            spacing: surface.narrow ? 1 : 5
            Repeater {
                model: surface.sections
                Controls.Button {
                    id: nav
                    required property var modelData
                    property bool active: surface.vault.page === modelData[0]
                    text: modelData[1]
                    Accessible.name: text
                    implicitWidth: modelData[0]==="settings" && !surface.narrow ? 42 : tabRow.implicitWidth + (surface.narrow ? 12 : 22)
                    implicitHeight: 32
                    padding: 0
                    hoverEnabled: true
                    contentItem: Item {
                        Row {
                            id: tabRow
                            anchors.centerIn: parent
                            spacing: 8
                            NavGlyph {
                                symbol: nav.modelData[0]
                                implicitWidth:21;implicitHeight:21
                                ink: nav.active ? Theme.accent : Theme.text
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            VaultUi.Section {
                                text: nav.text
                                visible:(nav.modelData[0]!=="settings" || surface.narrow) && (surface.width>600 || nav.active)
                                font.pixelSize:surface.narrow?13:14
                                font.weight:nav.active?Font.DemiBold:Font.Medium
                                color: nav.active ? Theme.accent : Theme.text
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                    background: Surface {
                        visible:nav.active || nav.hovered || nav.visualFocus
                        radius:6; tint:nav.active || nav.visualFocus ? Theme.accent : Theme.line
                        emphasis:nav.active ? 1 : 0.4
                    }
                    Controls.ToolTip.visible: hovered && modelData[0]==="settings"
                    Controls.ToolTip.text: text
                    onClicked: surface.vault.go(modelData[0])
                }
            }
        }
    }
}
