import QtQuick
import QtTest
import "../../../plugin" as Vault

TestCase {
    name: "VaultLiveHistory"
    Vault.LiveHistory {
        id: memory
    }
    function init() {
        memory.clear();
    }
    function snapshot(rows) {
        return {
            capacity: {
                pool: "gpu",
                total_mib: 2048,
                used_mib: null,
                budget_mib: 0
            },
            hardware: {
                device_name: "GPU"
            },
            instances: rows
        };
    }
    function instance(model, usage) {
        return {
            id: "chat",
            model: model,
            active: true,
            ready: true,
            usage: usage
        };
    }
    function test_zero_missing_and_unload() {
        const key = JSON.stringify(["chat", "model-a"]);
        memory.record(snapshot([instance("model-a", {
                decode_tps: 0
            })]));
        compare(memory.samples[0].rates[key], 0);
        compare(memory.samples[0].observed[key], null);
        compare(memory.samples[0].total, null);
        memory.record(snapshot([]));
        compare(memory.samples[0].sources[key].model, "model-a");
        compare(memory.samples[1].sources[key], undefined);
        verify(memory.events.some(e => e.message.includes("unloaded")));
    }
    function test_reusing_name_starts_another_series() {
        memory.record(snapshot([instance("model-a", {
                decode_tps: 4
            })]));
        memory.record(snapshot([instance("model-b", {
                decode_tps: 9
            })]));
        const first = Object.keys(memory.samples[0].rates)[0];
        const second = Object.keys(memory.samples[1].rates)[0];
        verify(first !== second);
        compare(memory.samples[1].rates[first], undefined);
        verify(memory.events.some(e => e.message.includes("loaded") && e.model === "model-b"));
    }
}
