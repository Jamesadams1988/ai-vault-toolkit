import QtQuick
import QtTest
import "../../../plugin" as Vault
import "../../../plugin/ModelFormat.js" as Format

Item {
    id: windowArea
    width: 1180; height: 780
    QtObject {
        id: fake
        property var inventory: ({
            models: [{id: "test", name: "Test model", bytes: 4294967296, budget_mib: 4096, ready: true}],
            capacity: {pool: "gpu", total_mib: 24576, available_mib: 6144, reserve_mib: 4096,
                       used_mib: 13107, budget_mib: 14336, external_mib: 0,
                       bands: [{model: "running", instance: "one", mib: 14336}]}
        })
        property var library: inventory.models
        property var runningModels: [{id: "one", model: "running", ready: true, harness: "llama"}]
        property var appearance: ({display: "cylinder", labels: true})
        property string previewId: ""
        property string previewEngine: ""
        property string previewProfile: ""
        property var previewData: ({})
        property bool previewBusy: false
        property bool working: false
        property bool loadingStatus: false
        property string statusError: ""
        property string response: "fits"
        property int previews: 0
        property int loads: 0
        function modelColor(id) { return "#bd8bff" }
        function formatMemory(mib) { return Format.formatGigabytes(Format.gigabytesFromMib(mib)) }
        function size(bytes) { return bytes ? (bytes / 1e9).toFixed(1) + " GB" : "" }
        function manage(id) {}
        function go(id) {}
        function act(args, text) {}
        function previewModel(id, engine, profile) {
            previewProfile = profile || ""
            previews++
            previewId = id; previewEngine = engine
            previewData = {state: response, pool: "gpu", limiting_pool: "gpu", required_mib: response === "fits" ? 4096 : 8192,
                available_mib: 6144, remaining_mib: response === "fits" ? 2048 : null,
                shortfall_mib: response === "conflict" ? 2048 : 0}
        }
        function clearPreview() { previewId = ""; previewData = {} }
        function loadPreview() { loads++ }
    }
    Vault.CapacityPage { id: page; anchors.fill: parent; vault: fake }
    Vault.CapacityGauge { id: audit; visible: false; vault: fake; preview: fake.previewData }
    SignalSpy { id: inspected; target: page; signalName: "inspectInstance" }
    TestCase {
        name: "Capacity"
        when: windowShown
        function init() {
            fake.clearPreview(); fake.response = "fits"; fake.previews = 0; fake.loads = 0
            windowArea.width = 1180
            page.contentItem.contentY = 0
            wait(40)
        }
        function test_click_model_and_choose_measured_recipe() {
            const original = fake.inventory
            const model = Object.assign({}, original.models[0], {name:"A very long model name with a descriptive media family and variant suffix", kind:"text", load_profiles:[
                {engine:"llama", profile:{id:"small", sessions:1, context:4096, mean_decode_tps:64.3}, preview:{required_mib:2048}},
                {engine:"llama", profile:{id:"parallel", sessions:3, context:8192, aggregate_tps:109}, preview:{required_mib:4096}}]})
            fake.inventory = Object.assign({}, original, {models:[model]})
            const row = findChild(page, "capacityModel-test")
            waitForItemPolished(page.contentItem.contentItem)
            mouseClick(row)
            tryCompare(fake, "previewId", "test")
            tryVerify(() => !!findChild(page, "recipeChoice-llama-parallel"))
            const choice = findChild(page, "recipeChoice-llama-parallel")
            mouseClick(choice)
            tryCompare(fake, "previewProfile", "parallel")
            compare(Format.measuredSpeed(model.load_profiles[0].profile), (64.3).toLocaleString(Qt.locale(),"f",1)+" tok/s tested")
            compare(Format.measuredSpeed(model.load_profiles[1].profile), (109).toLocaleString(Qt.locale(),"f",1)+" tok/s total tested")
            mouseClick(findChild(page, "capacityLoad"))
            compare(fake.loads,1)
            fake.inventory = original
        }
        function test_drag_preview_and_load() {
            const row = findChild(page, "capacityModel-test")
            const target = findChild(page, "capacityDropSurface")
            verify(row && target)
            const start = row.mapToItem(page, 16, 16)
            const dest = target.mapToItem(page, target.width/2, target.height/2)
            mousePress(page, start.x, start.y)
            mouseMove(page, start.x+12, start.y)
            mouseMove(page, start.x+24, start.y)
            mouseMove(page, dest.x, dest.y, 80)
            tryCompare(fake, "previewId", "test")
            fake.inventory = Object.assign({}, fake.inventory)
            compare(findChild(page, "capacityModel-test"), row)
            mouseRelease(page, dest.x, dest.y)
            const button = findChild(page, "capacityLoad")
            verify(button.visible && button.enabled)
            tryVerify(() => button.mapToItem(page, 0, 0).y < page.height)
            waitForItemPolished(page.contentItem.contentItem)
            waitForRendering(button)
            mouseClick(button)
            compare(fake.loads, 1)
            compare(fake.previews, 1)
        }
        function test_select_drawn_band() {
            const drawing = findChild(findChild(page, "capacityDropSurface"), "capacityBandDrawing")
            verify(drawing)
            inspected.clear()
            mouseClick(drawing, drawing.width / 2, drawing.height * 0.76)
            compare(inspected.count, 1)
            compare(inspected.signalArguments[0][0], "one")
            // The protected cap is informational.
            mouseClick(drawing, drawing.width / 2, drawing.height * 0.1)
            compare(inspected.count, 1)
            fake.appearance = {display: "bar", labels: true}
            waitForRendering(drawing)
            mouseClick(drawing, drawing.width / 2, drawing.height * .76)
            compare(inspected.count, 2)
            compare(inspected.signalArguments[1][0], "one")
            fake.appearance = {display: "cylinder", labels: true}
        }
        function test_overcommitted_reserve() {
            const initial = fake.inventory
            const cap = Object.assign({}, initial.capacity, {budget_mib: 28672, available_mib: 0,
                bands: [{instance: "one", model: "running", mib: 28672}]})
            fake.inventory = Object.assign({}, initial, {capacity: cap})
            compare(audit.overBudget, 8192)
            compare(audit.parts[0].size, 28672)
            compare(audit.parts[0].end, 20480)
            const reserve = audit.parts[audit.parts.length-1]
            compare(reserve.role, "reserve")
            compare(reserve.start, 20480)
            compare(reserve.end, 24576)
            fake.inventory = initial
        }
        function test_band_preview_matches_measured_budget() {
            compare(audit.parts.map(p => p.role).join(","), "model,free,reserve")
            compare(audit.parts.map(p => p.size).join(","), "14336,6144,4096")
            fake.previewModel("test", "auto")
            compare(audit.parts.map(p => p.role).join(","), "model,preview,free,reserve")
            compare(audit.parts.map(p => p.size).join(","), "14336,4096,2048,4096")
            compare(audit.parts[1].tint, fake.modelColor("test"))
            fake.response = "conflict"; fake.previewModel("test", "auto")
            compare(audit.blocked, true)
            compare(audit.parts.map(p => p.size).join(","), "14336,6144,4096")
            fake.response = "unknown"; fake.previewModel("test", "auto")
            compare(audit.parts.map(p => p.role).join(","), "model,free,reserve")
        }
        function test_narrow_keyboard_preview() {
            windowArea.width = 490
            waitForRendering(page)
            const row = findChild(page, "capacityModel-test")
            row.forceActiveFocus(); keyClick(Qt.Key_Space)
            tryCompare(fake, "previewId", "test")
            const button = findChild(page, "capacityLoad")
            waitForRendering(button)
            const pt = button.mapToItem(page, 0, 0)
            verify(pt.x >= 0 && pt.x + button.width <= page.width)
            verify(pt.y >= 0 && pt.y + button.height <= page.height)
            button.forceActiveFocus(); keyClick(Qt.Key_Space)
            compare(fake.loads, 1)
        }
        function test_conflict_and_unknown() {
            const row = findChild(page, "capacityModel-test")
            fake.response = "conflict"
            row.forceActiveFocus(); keyClick(Qt.Key_Return)
            tryCompare(fake, "previewId", "test")
            const preview = findChild(page, "capacityPreview")
            verify(preview.conflict); compare(preview.deficit, 2048)
            verify(!findChild(page, "capacityLoad").visible)
            const review = findChild(page, "reviewCapacityConflict")
            verify(review.visible)
            waitForItemPolished(page.contentItem.contentItem)
            waitForRendering(review)
            mouseClick(review)
            tryCompare(preview, "showingConflict", true)
            verify(findChild(page, "reviewUnloads").visible)
            fake.response = "unknown"; fake.previewModel("test", "auto")
            verify(!preview.conflict && !preview.fits)
            verify(!findChild(page, "capacityLoad").visible)
        }
    }
}
