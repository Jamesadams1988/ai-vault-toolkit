import QtQuick
import QtQuick.Controls.Basic as Controls
import "style"

// Small visual samples are deliberately unlabelled so they cannot resemble telemetry.
Controls.Button {
    id: tile
    required property string kind
    required property bool chosen
    property bool diagram: kind === "bar" || kind === "cylinder"
    text: kind === "bar" ? "Stacked bar" : kind[0].toUpperCase() + kind.slice(1)
    implicitHeight: diagram ? 68 : 96
    padding: 5
    hoverEnabled: true
    background: Surface {
        tint: tile.chosen || tile.visualFocus ? Theme.accent : Theme.line
        emphasis: tile.chosen ? .95 : .4
        radius: 7
    }
    contentItem: Item {
        Canvas {
            id: art
            anchors {
                left: parent.left
                top: parent.top
                bottom: parent.bottom
                right: parent.right
                bottomMargin: tile.diagram ? 0 : 18
            }
            property var paintKey: [width, height, Theme.glow, Theme.light, Theme.violet, Theme.cyan, Theme.amber, tile.kind]
            onPaintKeyChanged: requestPaint()
            onPaint: {
                const c = getContext("2d");
                c.reset();
                const w = width, h = height;
                if (w < 3 || h < 3)
                    return;
                const colors = ["#a149fb", "#12c7cb", "#ffb139"];
                function cylinder(x, y, ww, hh) {
                    c.save();
                    c.translate(x, y);
                    const rim = Math.max(1.5, ww * .07);
                    const bands = [[.00, .25, colors[0]], [.25, .21, colors[1]], [.46, .14, colors[2]], [.60, .24, "#32404c"], [.84, .16, "#778492"]];
                    for (const band of bands) {
                        const yy = (1 - band[0] - band[1]) * hh;
                        const grad = c.createLinearGradient(0, 0, ww, 0);
                        grad.addColorStop(0, band[2]);
                        grad.addColorStop(.18, Qt.darker(band[2], 1.65));
                        grad.addColorStop(.68, Qt.darker(band[2], 1.33));
                        grad.addColorStop(1, band[2]);
                        c.fillStyle = grad;
                        c.fillRect(0, yy, ww, hh * band[1] + .4);
                        c.beginPath();
                        c.ellipse(0, yy - rim, ww, rim * 2);
                        c.fill();
                        c.strokeStyle = Qt.lighter(band[2], 1.25);
                        c.lineWidth = .7;
                        c.stroke();
                    }
                    c.beginPath();
                    c.moveTo(0, 0);
                    c.lineTo(0, hh);
                    c.bezierCurveTo(4, hh + rim * 1.4, ww - 4, hh + rim * 1.4, ww, hh);
                    c.lineTo(ww, 0);
                    c.strokeStyle = "#9cabbc";
                    c.lineWidth = .8;
                    c.stroke();
                    c.restore();
                }
                if (tile.diagram) {
                    if (tile.kind === "cylinder") {
                        cylinder(w * .12, h * .12, Math.min(w * .24, 36), h * .74);
                    } else {
                        const xx = w * .05, yy = h * .23, ww = w * .90, hh = h * .34;
                        let start = xx;
                        for (const seg of [[.36, colors[0]], [.21, colors[1]], [.12, colors[2]], [.19, "#24303d"], [.12, "#778492"]]) {
                            const grad = c.createLinearGradient(0, yy, 0, yy + hh);
                            grad.addColorStop(0, Qt.lighter(seg[1], 1.25));
                            grad.addColorStop(1, Qt.darker(seg[1], 1.5));
                            c.fillStyle = grad;
                            c.fillRect(start, yy, seg[0] * ww, hh);
                            start += seg[0] * ww;
                        }
                        c.strokeStyle = "#647280";
                        c.lineWidth = .8;
                        c.strokeRect(xx, yy, ww, hh);
                    }
                    return;
                }
                const sx = 2, sy = 2, ww = w - 4, hh = h - 4;
                function theme(light) {
                    const base = light ? "#e9edf2" : "#07121b", edge = light ? "#bec7d0" : "#343d49";
                    c.fillStyle = base;
                    c.fillRect(sx, sy, ww, hh);
                    c.fillStyle = light ? "#cfd6de" : "#263546";
                    c.fillRect(sx, sy, ww, hh * .14);
                    c.strokeStyle = edge;
                    c.lineWidth = 1;
                    c.strokeRect(sx + 4, sy + hh * .21, ww * .30, hh * .7);
                    c.strokeRect(sx + ww * .38, sy + hh * .21, ww * .58, hh * .7);
                    cylinder(sx + ww * .09, sy + hh * .32, ww * .17, hh * .46);
                    for (let i = 0; i < 2; i++) {
                        c.beginPath();
                        for (let j = 0; j <= 27; j++) {
                            const x = sx + ww * (.40 + .52 * j / 27);
                            const y = sy + hh * (.49 + i * .24 - .11 * j / 27 + .04 * Math.sin(j * .72 + i) - .02 * Math.cos(j * 1.3));
                            if (!j)
                                c.moveTo(x, y);
                            else
                                c.lineTo(x, y);
                        }
                        c.strokeStyle = light ? (i ? "#7851ce" : "#009fa0") : (i ? colors[0] : colors[1]);
                        c.lineWidth = 1.4;
                        c.stroke();
                    }
                }
                theme(tile.kind === "light");
                if (tile.kind === "system") {
                    c.save();
                    c.beginPath();
                    c.moveTo(w * .80, 0);
                    c.lineTo(w, 0);
                    c.lineTo(w, h);
                    c.lineTo(w * .46, h);
                    c.closePath();
                    c.clip();
                    theme(true);
                    c.restore();
                }
            }
        }
        VaultUi.Label {
            text: tile.text
            font.bold: true
            font.pixelSize: 12
            anchors {
                left: parent.left
                leftMargin: tile.kind === "cylinder" ? parent.width * .41 : 0
                right: parent.right
                bottom: parent.bottom
                bottomMargin: tile.kind === "cylinder" ? parent.height * .33 : 0
            }
            horizontalAlignment: Text.AlignHCenter
        }
        Rectangle {
            visible: tile.chosen && !tile.diagram
            width: 16
            height: 16
            radius: 8
            anchors {
                right: parent.right
                top: parent.top
                margins: 3
            }
            color: Theme.amber
            VaultUi.Label {
                anchors.centerIn: parent
                text: "✓"
                color: Theme.bg
                font.bold: true
                font.pixelSize: 11
            }
        }
    }
}
