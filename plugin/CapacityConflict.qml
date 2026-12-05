import QtQuick
import QtQuick.Layouts
import "style"
import "ModelFormat.js" as Format

ColumnLayout {
    id: view
    required property var stateCard
    readonly property var vault:stateCard.vault
    readonly property var preview:stateCard.p
    readonly property var cap:stateCard.cap
    readonly property bool wide:width>855
    readonly property string requested:stateCard.model.name || vault.previewId
    readonly property string pool:stateCard.hostLimit?"system RAM":cap.pool==="gpu"?"GPU memory":"memory"
    readonly property real required:stateCard.hostLimit?preview.host_required_mib || 0:preview.required_mib || 0
    readonly property real available:stateCard.hostLimit?preview.host_available_mib || 0:preview.available_mib || 0
    readonly property var proposed: {
        const pieces = (cap.bands || []).filter(b=>typeof b.mib==="number" && b.mib>0)
                       .map(b=>({size:b.mib, tint:vault.modelColor(b.model), requested:false, reserve:false}))
        if (typeof preview.required_mib==="number" && preview.required_mib>0)
            pieces.push({size:preview.required_mib,tint:Theme.red,requested:true,reserve:false})
        if (typeof cap.reserve_mib==="number" && cap.reserve_mib>0)
            pieces.push({size:cap.reserve_mib,tint:Theme.muted,requested:false,reserve:true})
        return pieces
    }
    readonly property real projectedTotal:proposed.reduce((n,p)=>n+p.size,0)
    readonly property string budgetTarget: typeof cap.budget_mib==="number" && typeof preview.required_mib==="number" ?
        vault.formatMemory(cap.budget_mib+preview.required_mib):"Unmeasured"
    readonly property string limit:typeof cap.total_mib==="number" && typeof cap.reserve_mib==="number" ?
        vault.formatMemory(Math.max(0,cap.total_mib-cap.reserve_mib)):"Unmeasured"
    Layout.fillWidth:true
    spacing:8
    CapacityCard {
        Layout.fillWidth:true;illuminated:true;edge:Theme.red
        GridLayout {
            Layout.fillWidth:true; columns:view.wide?3:1;columnSpacing:12
            ColumnLayout {
                Layout.fillWidth:true;spacing:1
                VaultUi.Heading {text:"This model needs more capacity.";font.pixelSize:view.wide?26:21;Layout.fillWidth:true}
                VaultUi.Hint {text:view.requested+" needs "+vault.formatMemory(view.required)+" of "+view.pool+"; "+vault.formatMemory(view.available)+" is available.";Layout.fillWidth:true}
            }
            Item {
                implicitWidth:bannerLabel.implicitWidth+24;implicitHeight:38
                visible:view.wide
                Surface {anchors.fill:parent;tint:Theme.red;neutral:false;emphasis:1;radius:7}
                VaultUi.Section {id:bannerLabel;anchors.centerIn:parent;font.pixelSize:15
                    text:stateCard.hostLimit ? "Needs "+vault.formatMemory(stateCard.deficit)+" more system RAM" :
                        "Projected budgets "+view.budgetTarget+"   ·   Limit "+view.limit}
            }
            VaultUi.Action {text:"←  Back to recipes";selected:true;onClicked:stateCard.showingConflict=false}
        }
    }
    GridLayout {
        Layout.fillWidth:true;columns:view.wide?3:1;columnSpacing:8;rowSpacing:8
        CapacityCard {
            visible:view.wide;Layout.fillWidth:true;Layout.preferredWidth:0.93;Layout.alignment:Qt.AlignTop
            title:"Current capacity";icon:"memory";subtitle:vault.formatMemory(view.cap.total_mib)+" total"
            Item {
                visible:!stateCard.hostLimit
                Layout.fillWidth:true;implicitHeight:36
                Rectangle {
                    anchors.centerIn:parent;width:Math.min(176,parent.width*0.64);height:32;radius:6
                    color:Qt.alpha(Theme.red,0.09);border.color:Theme.red
                    Canvas {
                        anchors.fill:parent;property color ink:Theme.red
                        onInkChanged:requestPaint()
                        onPaint:{
                            const c=getContext("2d");c.reset();c.strokeStyle=Qt.alpha(ink,0.45).toString();c.lineWidth=1
                            c.beginPath();for(let k=0;k<width-7;k+=12){c.moveTo(k,29);c.lineTo(Math.min(width-4,k+22),4)}c.stroke()
                        }
                    }
                    VaultUi.Section {anchors.centerIn:parent;text:vault.formatMemory(stateCard.deficit)+" over";color:Theme.text;font.pixelSize:12}
                }
            }
            CapacityGauge {vault:view.vault;Layout.fillWidth:true;cylinderHeight:208;callouts:false;showLegend:true}
        }
        ColumnLayout {
            Layout.fillWidth:true;Layout.preferredWidth:1.37;Layout.alignment:Qt.AlignTop;spacing:8
            CapacityCard {
                Layout.fillWidth:true;illuminated:true;edge:Theme.red
                RowLayout {
                    Layout.fillWidth:true;spacing:10
                    ModelUi.Badge {label:Format.badge(view.requested,stateCard.model.kind);tint:vault.modelColor(vault.previewId);diameter:44}
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:3
                        VaultUi.Section {text:view.requested;Layout.fillWidth:true;font.pixelSize:19}
                        VaultUi.Label {text:vault.formatMemory(view.required)+" required − "+vault.formatMemory(view.available)+" available";Layout.fillWidth:true}
                        VaultUi.Section {text:vault.formatMemory(stateCard.deficit)+" short";color:Theme.red;font.pixelSize:18}
                    }
                }
            }
            CapacityCard {
                Layout.fillWidth:true;title:"Requested model";icon:"capacity"
                ModelUi.Fact {label:"Runtime profile";value:vault.formatMemory(view.required)}
                ModelUi.Fact {label:"Size on disk";value:vault.size(stateCard.model.bytes) || "Unmeasured"}
                ModelUi.Fact {label:"Available to load";value:vault.formatMemory(view.available)}
            }
            CapacityCard {
                Layout.fillWidth:true;title:"Preview only";illuminated:true;edge:Theme.red
                Row {
                    id:projectedBar
                    Layout.fillWidth:true;height:30
                    visible:!stateCard.hostLimit
                    Repeater {
                        model:view.proposed
                        Item {
                            required property var modelData
                            width:view.projectedTotal?projectedBar.width*modelData.size/view.projectedTotal:0;height:projectedBar.height;clip:true
                            Surface {anchors.fill:parent;tint:modelData.tint;neutral:false;inset:true;halo:false;emphasis:1;radius:2}
                            Canvas {
                                visible:modelData.requested || modelData.reserve;anchors.fill:parent;property color ink:modelData.tint
                                onInkChanged:requestPaint()
                                onPaint:{
                                    const c=getContext("2d");c.reset();c.strokeStyle=Qt.alpha(ink,0.38).toString()
                                    c.beginPath()
                                    for(let k=-height;k<width;k+=7){c.moveTo(k,height);c.lineTo(k+height,0)}
                                    c.stroke()
                                }
                            }
                            VaultUi.Section {visible:parent.width>38;anchors.centerIn:parent;text:vault.formatMemory(modelData.size);font.pixelSize:12}
                        }
                    }
                }
                VaultUi.Section {
                    Layout.fillWidth:true;color:Theme.red;horizontalAlignment:Text.AlignHCenter
                    text:stateCard.hostLimit ? "System RAM shortfall   "+vault.formatMemory(stateCard.deficit) : view.budgetTarget+" projected   ·   "+view.limit+" model limit"
                }
                VaultUi.Hint {Layout.fillWidth:true;text:view.preview.reason || "";visible:!!text}
            }
        }
        CapacityCard {
            Layout.fillWidth:true;Layout.alignment:Qt.AlignTop;Layout.preferredWidth:1.06
            title:"Make room";icon:"capacity"
            VaultUi.Hint {Layout.fillWidth:true;text:"Free at least "+vault.formatMemory(stateCard.deficit)+" of "+view.pool+"."}
            CapacityCard {
                Layout.fillWidth:true;illuminated:true;edge:Theme.amber
                visible:stateCard.candidates.length>0
                VaultUi.Section {text:"Review model swap";font.pixelSize:16}
                VaultUi.Hint {
                    Layout.fillWidth:true
                    text:stateCard.candidates.map(row=>row.instance.id+" ("+vault.formatMemory(row.amount)+")").join(" + ")
                }
                VaultUi.Action {
                    objectName:"reviewUnloads";text:stateCard.review?"Hide running models":"Review models to unload"
                    selected:true;Layout.fillWidth:true;onClicked:stateCard.review=!stateCard.review
                }
                Repeater {
                    model:stateCard.review?stateCard.candidates:[]
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth:true
                        VaultUi.Label {Layout.fillWidth:true;text:modelData.instance.id;color:vault.modelColor(modelData.instance.model)}
                        VaultUi.Action {text:"Unload";enabled:!vault.working;onClicked:vault.act(["stop","--instance",modelData.instance.id],"Unloading "+modelData.instance.id+"…")}
                    }
                }
            }
            CapacityOption {text:"Find a smaller model";detail:"Browse models that fit the current free capacity.";symbol:"find";onClicked:vault.go("find")}
            Repeater {
                model:stateCard.smaller
                VaultUi.Action {
                    required property var modelData
                    Layout.fillWidth:true;text:"Try "+modelData.engine+" · "+modelData.profile.id
                    enabled:!vault.working && !vault.previewBusy
                    onClicked:vault.previewModel(vault.previewId,modelData.engine,modelData.profile.id)
                }
            }
            CapacityOption {text:"Configure or optimize";detail:"Review local engines and measured memory profiles.";symbol:"settings";enabled:!vault.working && !!stateCard.model.ready;onClicked:vault.manage(vault.previewId)}
            CapacityOption {text:"Check again";detail:"Use the latest available memory reading.";symbol:"memory";enabled:!vault.previewBusy && !vault.working;onClicked:vault.previewModel(vault.previewId,vault.previewEngine,view.preview.profile || "")}
            VaultUi.Hint {text:"Protected headroom   "+vault.formatMemory(view.cap.reserve_mib);Layout.fillWidth:true}
        }
    }
    CapacityCard {
        Layout.fillWidth:true;visible:vault.runningModels.length>0
        title:"Running workspace";icon:"capacity"
        GridLayout {
            Layout.fillWidth:true; columns:view.width>935 ? 3 : view.width>620 ? 2 : 1;columnSpacing:6;rowSpacing:6
            Repeater {
                model:vault.runningModels
                CapacityRun {
                    required property var modelData
                    readonly property var model:(view.vault.inventory.models || []).find(m=>m.id===modelData.model) || {}
                    vault:view.vault;entry:modelData;name:model.name || modelData.model;kind:model.kind || ""
                }
            }
        }
    }
}
