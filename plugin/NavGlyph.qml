import QtQuick

Canvas {
    id: glyph
    property string symbol: "capacity"
    property color ink: "white"
    implicitWidth: 19
    implicitHeight: 19
    onInkChanged: requestPaint()
    onSymbolChanged: requestPaint()
    onPaint: {
        const c = getContext("2d");
        c.reset();
        c.scale(width / 24, height / 24);
        c.strokeStyle = ink;
        c.lineWidth = 1.65;
        c.lineCap = "round";
        c.lineJoin = "round";
        function line(pts, close) {
            c.beginPath();
            c.moveTo(pts[0], pts[1]);
            for (let i = 2; i < pts.length; i += 2)
                c.lineTo(pts[i], pts[i + 1]);
            if (close)
                c.closePath();
            c.stroke();
        }
        function circle(x, y, r) {
            c.beginPath();
            c.arc(x, y, r, 0, Math.PI * 2);
            c.stroke();
        }
        switch (symbol) {
        case "memory":
            c.strokeRect(6, 6, 12, 12);
            c.strokeRect(9, 9, 6, 6);
            for (let i = 8; i <= 16; i += 4) {
                line([i, 2, i, 5]);
                line([i, 19, i, 22]);
                line([2, i, 5, i]);
                line([19, i, 22, i]);
            }
            break;
        case "protected":
            c.beginPath();
            c.arc(12, 9, 4, Math.PI, 2 * Math.PI);
            c.stroke();
            line([8, 9, 8, 11]);
            line([16, 9, 16, 11]);
            c.strokeRect(5, 11, 14, 10);
            line([12, 14, 12, 17]);
            break;
        case "capacity":
            line([2, 7, 12, 2, 22, 7, 12, 12], true);
            line([2, 12, 12, 17, 22, 12]);
            line([2, 17, 12, 22, 22, 17]);
            break;
        case "live":
            line([1, 13, 6, 13, 9, 4, 13, 21, 16, 9, 18, 13, 23, 13]);
            break;
        case "find":
            circle(10, 10, 6.5);
            line([15, 15, 22, 22]);
            break;
        case "library":
            line([3, 4, 7, 4, 7, 20, 3, 20], true);
            line([10, 4, 13, 4, 13, 20, 10, 20], true);
            line([16, 5, 19, 4, 23, 19, 20, 20], true);
            break;
        case "addons":
            line([2, 6, 9, 6, 11, 8, 21, 8, 21, 20, 2, 20], true);
            break;
        case "settings":
            circle(12, 12, 6);
            circle(12, 12, 2);
            for (let i = 0; i < 8; i++) {
                const a = i * Math.PI / 4;
                line([12 + 6 * Math.cos(a), 12 + 6 * Math.sin(a), 12 + 9 * Math.cos(a), 12 + 9 * Math.sin(a)]);
            }
            break;
        }
    }
}
