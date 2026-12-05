import QtQuick

Canvas {
    id: glyph
    property string symbol: "capacity"
    property color ink: "white"
    implicitWidth: 19
    implicitHeight: 19
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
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
        case "unlocked":
            c.beginPath(); c.arc(12,9,4,Math.PI,1.95*Math.PI); c.stroke();
            c.strokeRect(5,11,14,10); line([8,9,8,11]); line([12,14,12,17]); break;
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
            line([2,8,12,2,22,8,12,14],true)
            line([2,12,12,18,22,12]); line([2,16,12,22,22,16]); break
        case "addons":
        case "folder": line([2,5,9,5,11.5,8,21,8,21,20,2,20],true); break
        case "external":
            line([13,3,21,3,21,11]);line([21,3,10,14]);line([10,5,4,5,4,20,19,20,19,14]);break
        case "download":
            line([12,2,12,15]);line([7,10,12,15,17,10]);line([3,15,3,20,21,20,21,15]);break
        case "save":
            line([4,3,17,3,21,7,21,21,3,21,3,3],true);line([7,3,7,9,16,9,16,3]);line([7,21,7,14,17,14,17,21]);break
        case "file":
            line([5,2,14,2,20,8,20,22,5,22],true);line([14,2,14,8,20,8]);line([9,13,16,13]);line([9,17,15,17]);break
        case "link":
            c.beginPath();c.moveTo(13,8);c.lineTo(16,5);c.bezierCurveTo(20,1,25,7,21,11);c.lineTo(17,15);c.quadraticCurveTo(14,18,11,15);c.stroke()
            c.beginPath();c.moveTo(11,16);c.lineTo(8,19);c.bezierCurveTo(4,23,-1,17,3,13);c.lineTo(7,9);c.quadraticCurveTo(10,6,13,9);c.stroke();break
        case "stop": c.strokeRect(5,5,14,14);break
        case "compact": c.strokeRect(2,4,20,16);line([3,14,21,14]);break
        case "expand": line([3,9,3,3,9,3]);line([15,21,21,21,21,15]);line([3,3,9,9]);line([21,21,15,15]);break
        case "close": line([5,5,19,19]);line([19,5,5,19]);break
        case "settings":
            c.beginPath()
            for(let i=0;i<8;i++) {
                for(const point of [[-.50,7.7],[-.26,7.7],[-.19,10],[.19,10],[.26,7.7]]) {
                    const a = (i+point[0])*Math.PI/4
                    const x=12+point[1]*Math.cos(a), y=12+point[1]*Math.sin(a)
                    if (i===0 && point[0]===-.50) c.moveTo(x,y); else c.lineTo(x,y)
                }
            }
            c.closePath();c.stroke();circle(12,12,3.2);break
        }
    }
}
