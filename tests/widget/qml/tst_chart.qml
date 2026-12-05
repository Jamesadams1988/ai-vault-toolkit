import QtQuick
import QtTest
import "../../../plugin/LiveSeries.js" as Plot

TestCase {
    name: "ChartMeasurements"

    function test_observed_bands_and_independent_total() {
        const series = [
            {
                field: "budget"
            },
            {
                field: "total"
            },
            {
                field: "observed",
                id: "a"
            },
            {
                field: "observed",
                id: "b"
            }
        ];
        const samples = [
            {
                time: 1000,
                budget: 14336,
                total: 10240,
                observed: {
                    a: 4096,
                    b: 3072
                }
            },
            {
                time: 4000,
                budget: 14336,
                total: 10240,
                observed: {
                    a: null,
                    b: 2048
                }
            },
            {
                time: 7000,
                budget: 14336,
                total: 11264,
                observed: {
                    a: 5120,
                    b: 2048
                }
            }
        ];
        const result = Plot.build(samples, series, true);
        compare(result.peak, 14);
        compare(result.tracks[1].runs[0][0].high, 10);
        compare(result.tracks[2].runs.length, 2);
        compare(result.tracks[3].runs[0][0].low, 4);
        compare(result.tracks[3].runs[0][0].high, 7);
        compare(result.tracks[3].runs[0][1].low, 0);
        compare(result.tracks[3].latest, 2);
    }

    function test_missing_and_paused_generation() {
        const result = Plot.build([
            {
                time: 1000,
                rates: {
                    a: 0
                }
            },
            {
                time: 15000,
                rates: {
                    a: 8
                }
            },
            {
                time: 18000,
                rates: {}
            }
        ], [
            {
                field: "rates",
                id: "a"
            }
        ], false);
        compare(result.tracks[0].runs.length, 2);
        compare(result.tracks[0].latest, null);
        compare(result.tracks[0].runs[0][0].high, 0);
        verify(!Plot.build([], [], true).valid);
    }
}
