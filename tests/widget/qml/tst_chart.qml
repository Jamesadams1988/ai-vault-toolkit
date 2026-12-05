import QtQuick
import QtTest
import "../../../plugin/LiveSeries.js" as Plot
import "../../../plugin/ModelFormat.js" as Format

TestCase {
    name: "ChartMeasurements"

    function test_decimal_memory_labels() {
        compare(Format.formatGigabytes(Format.gigabytesFromMib(24576)), (25.8).toLocaleString(Qt.locale(), "f", 1) + " GB");
        compare(Format.formatGigabytes(Format.gigabytesFromMib(4096)), (4.3).toLocaleString(Qt.locale(), "f", 1) + " GB");
        compare(Format.formatGigabytes(Format.gigabytesFromMib(0)), (0).toLocaleString(Qt.locale(), "f", 0) + " GB");
        compare(Format.formatGigabytes(Format.gigabytesFromMib(null)), "Unmeasured");
        compare(Format.formatGigabytes(Format.gigabytesFromMib(1)), (0.001).toLocaleString(Qt.locale(), "f", 3) + " GB");
    }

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
        fuzzyCompare(result.peak, 15.032385536, 0.000000001);
        fuzzyCompare(result.tracks[1].runs[0][0].high, 10.73741824, 0.000000001);
        compare(result.tracks[2].runs.length, 2);
        fuzzyCompare(result.tracks[3].runs[0][0].low, 4.294967296, 0.000000001);
        fuzzyCompare(result.tracks[3].runs[0][0].high, 7.516192768, 0.000000001);
        compare(result.tracks[3].runs[0][1].low, 0);
        fuzzyCompare(result.tracks[3].latest, 2.147483648, 0.000000001);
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
