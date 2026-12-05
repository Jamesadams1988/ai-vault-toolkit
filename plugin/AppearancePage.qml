import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as Controls
import "style"
import "ModelFormat.js" as Format

VaultUi.Scroller {
    id: view
    required property var vault
    property string section: "Appearance"
    property string editColor: ""
    property int dragFrom: -1
    property int dragTo: -1
    readonly property bool wide: availableWidth >= 900
    readonly property var sections: [["Appearance", "settings"], ["Hardware", "memory"], ["Engines", "capacity"], ["Storage", "library"], ["Chat apps", "addons"], ["Widgets", "live"]]
    readonly property var widgetNames: ({
            memory: "GPU memory",
            speed: "Decode speed",
            instances: "Request queue",
            events: "Event timeline"
        })
    readonly property var widgetHelp: ({
            memory: "Budgets and observed memory",
            speed: "Token generation over time",
            instances: "Active and queued requests",
            events: "Loads and activity from the last 5 minutes"
        })
    function change(key, value) {
        Theme.setPreference(key, value);
    }
    function widgetEnabled(key) {
        return Theme.prefs.widgets.includes(key);
    }
    function toggleWidget(key) {
        const rows = Theme.prefs.widgets.slice(), idx = rows.indexOf(key);
        if (idx < 0)
            rows.push(key);
        else
            rows.splice(idx, 1);
        change("widgets", rows);
    }
    function moveWidget(key, step) {
        const rows = Theme.prefs.widgets.slice(), a = rows.indexOf(key), b = a + step;
        if (a < 0 || b < 0 || b >= rows.length)
            return;
        rows.splice(a, 1);
        rows.splice(b, 0, key);
        change("widgets", rows);
    }
    ColumnLayout {
        width: view.availableWidth
        spacing: 8
        GridLayout {
            Layout.fillWidth: true
            columns: view.wide ? 3 : 1
            columnSpacing: 9
            rowSpacing: 7
            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: view.wide ? 160 : 1
                Layout.maximumWidth: view.wide ? 188 : 10000
                Layout.alignment: Qt.AlignTop
                spacing: 7
                RowLayout {
                    Layout.fillWidth: true
                    NavGlyph {
                        symbol: "settings"
                        ink: Theme.text
                        implicitWidth: 26
                        implicitHeight: 26
                    }
                    VaultUi.Heading {
                        text: "Settings"
                        font.pixelSize: 24
                    }
                }
                VaultUi.Hint {
                    visible: view.wide
                    text: "Make this workspace yours."
                    font.pixelSize: 12
                }
                VaultUi.Rule {
                    visible: view.wide
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: view.wide ? 1 : Math.max(2, Math.min(6, Math.floor(view.availableWidth / 108)))
                    rowSpacing: 6
                    columnSpacing: 5
                    Repeater {
                        model: view.sections
                        Controls.Button {
                            id: tab
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: view.wide ? 40 : 30
                            text: modelData[0]
                            onClicked: view.section = text
                            hoverEnabled: true
                            background: Surface {
                                tint: view.section === tab.text ? Theme.accent : Theme.line
                                emphasis: view.section === tab.text ? .95 : .35
                                radius: 6
                            }
                            contentItem: RowLayout {
                                spacing: 7
                                NavGlyph {
                                    symbol: tab.modelData[1]
                                    ink: view.section === tab.text ? Theme.accent : Theme.muted
                                }
                                VaultUi.Label {
                                    text: tab.text
                                    Layout.fillWidth: true
                                    font.pixelSize: 14
                                    font.bold: view.section === tab.text
                                }
                                VaultUi.Hint {
                                    text: "›"
                                    visible: view.wide
                                }
                            }
                        }
                    }
                }
            }
            SettingsBox {
                visible: view.section === "Appearance"
                Layout.preferredWidth: 448
                Layout.alignment: Qt.AlignTop
                title: "Appearance"
                subtitle: "Visual style, colors, and layout for your AI Vault workspace."
                VaultUi.Section {
                    text: "Theme"
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: ["dark", "light", "system"]
                        AppearanceTile {
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            kind: modelData
                            chosen: Theme.prefs.theme === kind
                            onClicked: view.change("theme", kind)
                        }
                    }
                }
                VaultUi.Rule {}
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    VaultUi.Section {
                        height: 30
                        text: "Accent color"
                    }
                    Repeater {
                        model: [["Amber", Theme.amber], ["Cyan", Theme.cyan], ["Violet", Theme.violet]]
                        AppearanceChoice {
                            required property var modelData
                            text: modelData[0]
                            swatch: modelData[1]
                            tint: modelData[1]
                            chosen: Theme.prefs.accent === text.toLowerCase()
                            onClicked: view.change("accent", text.toLowerCase())
                        }
                    }
                }
                VaultUi.Rule {}
                VaultUi.Section {
                    text: "Capacity display"
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 7
                    Repeater {
                        model: ["cylinder", "bar"]
                        AppearanceTile {
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            kind: modelData
                            chosen: Theme.prefs.display === kind
                            onClicked: view.change("display", kind)
                        }
                    }
                }
                VaultUi.Rule {}
                VaultUi.Section {
                    text: "Model colors"
                }
                VaultUi.Hint {
                    visible: !vault.library.length
                    text: "Downloaded models appear here."
                }
                ListView {
                    id: modelColors
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentWidth > width ? 40 : 33
                    orientation: ListView.Horizontal
                    spacing: 4
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    model: vault.library
                    Controls.ScrollBar.horizontal: Controls.ScrollBar {
                        policy: modelColors.contentWidth > modelColors.width ? Controls.ScrollBar.AlwaysOn : Controls.ScrollBar.AlwaysOff
                    }
                    delegate: Controls.Button {
                        id: colorButton
                        required property var modelData
                        readonly property color ink: vault.modelColor(modelData.id)
                        text: modelData.name
                        Accessible.name: "Change color for " + text
                        implicitHeight: 31
                        implicitWidth: Math.min(185, modelText.advanceWidth + 68)
                        TextMetrics {
                            id: modelText
                            font.pixelSize: 11
                            text: colorButton.text
                        }
                        background: Surface {
                            tint: colorButton.ink
                            emphasis: view.editColor === colorButton.modelData.id ? .92 : .4
                            radius: 5
                        }
                        contentItem: RowLayout {
                            id: nameRow
                            spacing: 4
                            ModelUi.Badge {
                                label: Format.badge(colorButton.modelData.name, colorButton.modelData.kind)
                                tint: colorButton.ink
                                diameter: 20
                            }
                            VaultUi.Label {
                                text: colorButton.text
                                font.pixelSize: 11
                                Layout.fillWidth: true
                                maximumLineCount: 1
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                width: 10
                                height: 10
                                radius: 2
                                color: colorButton.ink
                            }
                        }
                        onClicked: view.editColor = view.editColor === modelData.id ? "" : modelData.id
                    }
                }
                RowLayout {
                    visible: !!view.editColor
                    Layout.fillWidth: true
                    Repeater {
                        model: Theme.swatches
                        Controls.Button {
                            id: colorChoice
                            required property int index
                            required property var modelData
                            implicitWidth: 24
                            implicitHeight: 23
                            Accessible.name: "Use " + ["violet", "cyan", "amber", "blue", "green", "pink"][index]
                            background: Rectangle {
                                color: colorChoice.modelData
                                radius: 5
                                border.color: Theme.text
                                border.width: colorChoice.visualFocus ? 2 : 0
                            }
                            onClicked: {
                                const colors = Object.assign({}, Theme.prefs.colors);
                                colors[view.editColor] = index;
                                view.change("colors", colors);
                                view.editColor = "";
                            }
                        }
                    }
                }
                VaultUi.Rule {}
                RowLayout {
                    Layout.fillWidth: true
                    VaultUi.Section {
                        text: "Glow intensity"
                    }
                    Controls.Slider {
                        id: slider
                        Layout.fillWidth: true
                        Accessible.name: "Glow intensity"
                        from: 0
                        to: 1
                        stepSize: .05
                        value: Theme.glow
                        onMoved: view.change("glow", Number(value.toFixed(2)))
                        background: Rectangle {
                            x: slider.leftPadding
                            y: slider.topPadding + (slider.availableHeight - height) / 2
                            width: slider.availableWidth
                            height: 5
                            radius: 3
                            color: Theme.line
                            Rectangle {
                                width: parent.width * slider.visualPosition
                                height: parent.height
                                radius: 3
                                color: Theme.violet
                            }
                        }
                        handle: Rectangle {
                            implicitWidth: 15
                            implicitHeight: 15
                            radius: 8
                            x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                            y: slider.topPadding + (slider.availableHeight - height) / 2
                            color: Theme.violet
                            border.color: Theme.text
                        }
                    }
                    VaultUi.Hint {
                        text: Theme.glow === 0 ? "Off" : Theme.glow < .35 ? "Low" : Theme.glow < .8 ? "Moderate" : "Bright"
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 7
                    VaultUi.Section {
                        text: "Motion"
                        height: 30
                    }
                    AppearanceChoice {
                        text: "Subtle"
                        chosen: Theme.motion
                        onClicked: view.change("motion", true)
                    }
                    AppearanceChoice {
                        text: "Off"
                        chosen: !Theme.motion
                        onClicked: view.change("motion", false)
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    AppearanceChoice {
                        text: "Capacity labels"
                        chosen: Theme.prefs.labels
                        onClicked: view.change("labels", !Theme.prefs.labels)
                    }
                    AppearanceChoice {
                        text: "Comfortable"
                        chosen: !Theme.compact
                        onClicked: view.change("density", "comfortable")
                    }
                    AppearanceChoice {
                        text: "Compact"
                        chosen: Theme.compact
                        onClicked: view.change("density", "compact")
                    }
                }
                VaultUi.Rule {}
                VaultUi.Action {
                    text: "Reset appearance"
                    onClicked: {
                        view.editColor = "";
                        Theme.reset();
                    }
                }
            }
            ColumnLayout {
                visible: ["Appearance", "Widgets"].includes(view.section)
                Layout.columnSpan: view.wide && view.section === "Widgets" ? 2 : 1
                Layout.preferredWidth: 524
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 9
                SettingsBox {
                    title: "Live preview"
                    subtitle: "Your dashboard with the current appearance settings."
                    symbol: "live"
                    Loader {
                        Layout.fillWidth: true
                        Layout.preferredHeight: width * .49
                        active: view.visible
                        sourceComponent: Component {
                            AppearancePreview {
                                vault: view.vault
                            }
                        }
                    }
                }
                SettingsBox {
                    title: "Widgets"
                    subtitle: "Choose and arrange the panels shown on Live."
                    symbol: "capacity"
                    Repeater {
                        model: Theme.prefs.widgets.concat(Object.keys(view.widgetNames).filter(k => !view.widgetEnabled(k)))
                        Item {
                            id: widget
                            required property string modelData
                            readonly property int pos: Theme.prefs.widgets.indexOf(modelData)
                            Layout.fillWidth: true
                            implicitHeight: 36
                            Surface {
                                anchors.fill: parent
                                neutral: true
                                radius: 5
                            }
                            Rectangle {
                                visible: view.dragTo === widget.pos && view.dragFrom !== view.dragTo && view.dragFrom >= 0
                                width: parent.width
                                height: 2
                                y: view.dragTo > view.dragFrom ? parent.height - 2 : 0
                                color: Theme.accent
                                radius: 1
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 4
                                spacing: 5
                                Item {
                                    Layout.preferredWidth: 14
                                    Layout.fillHeight: true
                                    VaultUi.Hint {
                                        anchors.centerIn: parent
                                        text: "⠿"
                                        color: widget.pos >= 0 ? Theme.muted : Theme.line
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: widget.pos >= 0
                                        preventStealing: true
                                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        property real origin: 0
                                        onPressed: event => {
                                            origin = event.y;
                                            view.dragFrom = widget.pos;
                                            view.dragTo = widget.pos;
                                        }
                                        onPositionChanged: event => {
                                            if (!pressed)
                                                return;
                                            const step = widget.height + (Theme.compact ? 5 : 8);
                                            view.dragTo = Math.max(0, Math.min(Theme.prefs.widgets.length - 1, view.dragFrom + Math.round((event.y - origin) / step)));
                                        }
                                        onReleased: {
                                            const delta = view.dragTo - view.dragFrom;
                                            view.dragFrom = -1;
                                            view.dragTo = -1;
                                            if (delta)
                                                view.moveWidget(widget.modelData, delta);
                                        }
                                        onCanceled: {
                                            view.dragFrom = -1;
                                            view.dragTo = -1;
                                        }
                                    }
                                }
                                Controls.Button {
                                    id: check
                                    implicitWidth: 25
                                    implicitHeight: 26
                                    text: widget.pos >= 0 ? "Shown" : "Hidden"
                                    Accessible.name: text + " · " + view.widgetNames[widget.modelData]
                                    background: Rectangle {
                                        anchors.centerIn: parent
                                        width: 15
                                        height: 15
                                        radius: 3
                                        color: widget.pos >= 0 ? Theme.accent : Theme.panel
                                        border.color: widget.pos >= 0 ? Theme.accent : Theme.line
                                    }
                                    contentItem: VaultUi.Label {
                                        text: widget.pos >= 0 ? "✓" : ""
                                        color: Theme.bg
                                        horizontalAlignment: Text.AlignHCenter
                                        font.bold: true
                                        padding: 0
                                    }
                                    onClicked: view.toggleWidget(widget.modelData)
                                }
                                NavGlyph {
                                    symbol: ({
                                            memory: "memory",
                                            speed: "live",
                                            instances: "library",
                                            events: "capacity"
                                        })[widget.modelData]
                                    ink: Theme.text
                                    implicitWidth: 16
                                    implicitHeight: 16
                                }
                                VaultUi.Label {
                                    text: view.widgetNames[widget.modelData]
                                    Layout.preferredWidth: 104
                                    font.pixelSize: 13
                                }
                                VaultUi.Hint {
                                    visible: widget.width > 400
                                    text: view.widgetHelp[widget.modelData]
                                    Layout.fillWidth: true
                                    font.pixelSize: 11
                                    maximumLineCount: 1
                                    elide: Text.ElideRight
                                }
                                Item {
                                    visible: widget.width <= 400
                                    Layout.fillWidth: true
                                }
                                VaultUi.Action {
                                    text: "↑"
                                    Accessible.name: "Move up"
                                    visible: widget.pos >= 0
                                    enabled: widget.pos > 0
                                    implicitWidth: 27
                                    implicitHeight: 25
                                    leftPadding: 3
                                    rightPadding: 3
                                    quiet: true
                                    onClicked: view.moveWidget(widget.modelData, -1)
                                }
                                VaultUi.Action {
                                    text: "↓"
                                    Accessible.name: "Move down"
                                    visible: widget.pos >= 0
                                    enabled: widget.pos < Theme.prefs.widgets.length - 1
                                    implicitWidth: 27
                                    implicitHeight: 25
                                    leftPadding: 3
                                    rightPadding: 3
                                    quiet: true
                                    onClicked: view.moveWidget(widget.modelData, 1)
                                }
                            }
                        }
                    }
                }
            }
            SettingsBox {
                visible: !["Appearance", "Widgets"].includes(view.section)
                Layout.columnSpan: view.wide ? 2 : 1
                Layout.alignment: Qt.AlignTop
                title: view.section
                Repeater {
                    model: view.section === "Hardware" ? [["Device", vault.inventory.hardware?.device_name || "Unavailable"], ["Memory pool", vault.poolTitle()], ["Total capacity", vault.formatMemory(vault.inventory.capacity?.total_mib)], ["Available to load", vault.formatMemory(vault.inventory.capacity?.available_mib)], ["Protected headroom", vault.formatMemory(vault.inventory.capacity?.reserve_mib)]] : view.section === "Engines" ? (vault.inventory.harnesses || []).map(h => [h.name, h.installed ? "Installed" : "Unavailable"]) : view.section === "Storage" ? [["Downloaded", vault.size(vault.inventory.downloaded_bytes) || "No downloaded files"], ["Available disk space", vault.size(vault.inventory.hardware?.disk_free_bytes) || "Unmeasured"]] : []
                    ModelUi.Fact {
                        required property var modelData
                        label: modelData[0]
                        value: modelData[1]
                    }
                }
                VaultUi.Hint {
                    visible: view.section === "Chat apps"
                    text: "Open a model’s configuration to see compatible chat apps and set up a local connection."
                    Layout.fillWidth: true
                }
                VaultUi.Hint {
                    visible: view.section === "Engines" && !(vault.inventory.harnesses || []).length
                    text: "Engine availability has not been reported."
                }
                VaultUi.Action {
                    visible: view.section === "Engines" || view.section === "Chat apps"
                    text: "My models"
                    onClicked: vault.go("library")
                }
                VaultUi.Action {
                    visible: view.section === "Storage"
                    text: "Open vault folder"
                    onClicked: vault.act(["folder"], "Opening local files…")
                }
                VaultUi.Action {
                    visible: view.section === "Hardware"
                    text: "View capacity"
                    onClicked: vault.go("capacity")
                }
            }
        }
    }
}
