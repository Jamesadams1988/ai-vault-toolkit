import QtQuick

QtObject {
    id: history
    property var samples: []
    property var events: []
    property var previous: null
    property string pool: ""
    function note(list, time, message, model) {
        list.unshift({
            time: time,
            message: message,
            model: model || ""
        });
    }
    function number(value) {
        return typeof value === "number" && Number.isFinite(value) ? value : null;
    }
    function clear() {
        samples = [];
        previous = null;
        events = [];
        pool = "";
    }
    function record(data) {
        const now = Date.now();
        const capacity = data.capacity || {};
        const identity = [capacity.pool, (data.hardware || {}).device_name, capacity.total_mib].join("/");
        if (identity !== pool) {
            clear();
            pool = identity;
        }
        const rates = {}, observed = {}, sources = {}, current = {};
        const recent = events.filter(e => e.time >= now - 1800000);
        const rows = (data.instances || []).filter(i => i.active);
        if (previous === null)
            note(recent, now, "Monitoring started");
        for (const item of rows) {
            const usage = item.usage || {};
            current[item.id] = {
                model: item.model,
                ready: item.ready,
                active: number(usage.active_requests)
            };
            const seriesKey = JSON.stringify([item.id, item.model]);
            sources[seriesKey] = {
                instance: item.id,
                model: item.model
            };
            rates[seriesKey] = number(usage.decode_tps);
            observed[seriesKey] = number(item.observed_mib);
            if (previous !== null && (!previous[item.id] || previous[item.id].model !== item.model))
                note(recent, now, "Instance loaded · " + item.id, item.model);
            else if (previous && previous[item.id]) {
                const old = previous[item.id];
                if (item.ready && !old.ready)
                    note(recent, now, "Instance ready · " + item.id, item.model);
                if (usage.active_requests > 0 && old.active === 0)
                    note(recent, now, "Request started · " + item.id, item.model);
            }
        }
        if (previous)
            for (const id of Object.keys(previous)) {
                if (!current[id])
                    note(recent, now, "Instance unloaded · " + id, previous[id].model);
            }
        // A missed poll or time spent outside the dashboard is a gap in the plot.
        samples = samples.filter(s => s.time >= now - 1800000).concat([
            {
                time: now,
                total: number(capacity.used_mib),
                budget: number(capacity.budget_mib),
                rates: rates,
                observed: observed,
                sources: sources
            }
        ]).slice(-620);
        previous = current;
        events = recent.slice(0, 240);
    }
}
