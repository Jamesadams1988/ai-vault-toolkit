import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"

VaultUi.Scroller {
    id: view
    required property var vault
    readonly property var widgetNames: ({
            memory: "Memory over time",
            speed: "Generation speed",
            instances: "Running instances",
            events: "Event timeline"
        })
    function widgetEnabled(key) {
        return Theme.prefs.widgets.includes(key);
    }
    function toggleWidget(key) {
        const rows = Theme.prefs.widgets.slice();
        const idx = rows.indexOf(key);
        if (idx < 0)
            rows.push(key);
        else
            rows.splice(idx, 1);
        Theme.setPreference("widgets", rows);
    }
    function moveWidget(key, step) {
        const rows = Theme.prefs.widgets.slice(), from = rows.indexOf(key), to = from + step;
        if (to < 0 || to >= rows.length || from < 0)
            return;
        rows.splice(from, 1);
        rows.splice(to, 0, key);
        Theme.setPreference("widgets", rows);
    }
    component Choices: ColumnLayout {
        id: choice
        required property string title
        required property string key
        required property var entries
        Layout.fillWidth: true
        spacing: 6
        VaultUi.Section {
            text: choice.title
        }
        Flow {
            Layout.fillWidth: true
            spacing: 5
            Repeater {
                model: choice.entries
                VaultUi.Action {
                    required property var modelData
                    text: modelData[0]
                    selected: Theme.prefs[choice.key] === modelData[1]
                    onClicked: Theme.setPreference(choice.key, modelData[1])
                }
            }
        }
    }
    ColumnLayout {
        width: view.availableWidth
        spacing: 12
        VaultUi.Heading {
            text: "Settings"
        }
        GridLayout {
            Layout.fillWidth: true
            columns: view.availableWidth > 730 ? 2 : 1
            columnSpacing: 12
            rowSpacing: 12
            VaultUi.Card {
                Layout.fillWidth: true
                Layout.preferredWidth: 450
                Layout.alignment: Qt.AlignTop
                implicitHeight: appearanceForm.implicitHeight + 32
                ColumnLayout {
                    id: appearanceForm
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 13
                    VaultUi.Section {
                        text: "Appearance"
                        font.pixelSize: 18
                    }
                    Choices {
                        title: "Theme"
                        key: "theme"
                        entries: [["Dark", "dark"], ["Light", "light"], ["System", "system"]]
                    }
                    Choices {
                        title: "Accent color"
                        key: "accent"
                        entries: [["Amber", "amber"], ["Cyan", "cyan"], ["Violet", "violet"]]
                    }
                    Choices {
                        title: "Capacity display"
                        key: "display"
                        entries: [["Cylinder", "cylinder"], ["Stacked bar", "bar"]]
                    }
                    Choices {
                        title: "Capacity labels"
                        key: "labels"
                        entries: [["Show", true], ["Hide", false]]
                    }
                    Choices {
                        title: "Glow intensity"
                        key: "glow"
                        entries: [["Off", 0], ["Subtle", 0.3], ["Moderate", 0.6], ["Bright", 1]]
                    }
                    Choices {
                        title: "Motion"
                        key: "motion"
                        entries: [["Subtle", true], ["Off", false]]
                    }
                    Choices {
                        title: "Density"
                        key: "density"
                        entries: [["Comfortable", "comfortable"], ["Compact", "compact"]]
                    }
                    VaultUi.Action {
                        text: "Reset appearance"
                        onClicked: Theme.reset()
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 540
                Layout.alignment: Qt.AlignTop
                spacing: 12
                VaultUi.Card {
                    Layout.fillWidth: true
                    implicitHeight: previewLayout.implicitHeight + 28
                    ColumnLayout {
                        id: previewLayout
                        anchors.fill: parent
                        anchors.margins: 14
                        VaultUi.Section {
                            text: "Live preview"
                            font.pixelSize: 18
                        }
                        CapacityGauge {
                            vault: view.vault
                            Layout.fillWidth: true
                            compact: false
                            showLegend: false
                        }
                    }
                }
                VaultUi.Card {
                    Layout.fillWidth: true
                    implicitHeight: widgetList.implicitHeight + 28
                    ColumnLayout {
                        id: widgetList
                        anchors.fill: parent
                        anchors.margins: 14
                        VaultUi.Section {
                            text: "Live dashboard widgets"
                            font.pixelSize: 18
                        }
                        Repeater {
                            model: Theme.prefs.widgets.concat(Object.keys(view.widgetNames).filter(k => !view.widgetEnabled(k)))
                            RowLayout {
                                id: widget
                                required property string modelData
                                readonly property int position: Theme.prefs.widgets.indexOf(modelData)
                                Layout.fillWidth: true
                                VaultUi.Label {
                                    text: view.widgetNames[widget.modelData]
                                    Layout.fillWidth: true
                                }
                                VaultUi.Action {
                                    text: "↑"
                                    Accessible.name: "Move " + view.widgetNames[widget.modelData] + " up"
                                    visible: widget.position >= 0
                                    enabled: widget.position > 0
                                    onClicked: view.moveWidget(widget.modelData, -1)
                                }
                                VaultUi.Action {
                                    text: "↓"
                                    Accessible.name: "Move " + view.widgetNames[widget.modelData] + " down"
                                    visible: widget.position >= 0
                                    enabled: widget.position < Theme.prefs.widgets.length - 1
                                    onClicked: view.moveWidget(widget.modelData, 1)
                                }
                                VaultUi.Action {
                                    text: widget.position >= 0 ? "Shown" : "Hidden"
                                    selected: widget.position >= 0
                                    onClicked: view.toggleWidget(widget.modelData)
                                }
                            }
                        }
                    }
                }
                VaultUi.Card {
                    Layout.fillWidth: true
                    implicitHeight: colors.implicitHeight + 28
                    ColumnLayout {
                        id: colors
                        anchors.fill: parent
                        anchors.margins: 14
                        VaultUi.Section {
                            text: "Model colors"
                            font.pixelSize: 18
                        }
                        VaultUi.Hint {
                            visible: !view.vault.library.length
                            text: "Downloaded models appear here."
                        }
                        Repeater {
                            model: view.vault.library
                            ColumnLayout {
                                id: row
                                required property var modelData
                                Layout.fillWidth: true
                                VaultUi.Label {
                                    Layout.fillWidth: true
                                    text: row.modelData.name
                                    color: view.vault.modelColor(row.modelData.id)
                                }
                                Row {
                                    spacing: 6
                                    Repeater {
                                        model: Theme.swatches
                                        Controls.Button {
                                            id: swatch
                                            required property int index
                                            required property var modelData
                                            implicitWidth: 28
                                            implicitHeight: 26
                                            Accessible.name: "Set " + row.modelData.name + " color to " + ["violet", "cyan", "amber", "blue", "green", "pink"][index]
                                            background: Rectangle {
                                                radius: 5
                                                color: swatch.modelData
                                                border.color: Theme.text
                                                border.width: swatch.visualFocus || String(view.vault.modelColor(row.modelData.id)) === String(swatch.modelData) ? 2 : 0
                                            }
                                            onClicked: {
                                                const c = Object.assign({}, Theme.prefs.colors);
                                                c[row.modelData.id] = index;
                                                Theme.setPreference("colors", c);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
