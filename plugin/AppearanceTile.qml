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
                function pillar(x, y, ww, hh) {
                    const bands = [[.00,.29,colors[0]],[.29,.22,colors[1]],[.51,.12,colors[2]],[.63,.22,"#26343f"],[.85,.15,"#768493"]];
                    for (const band of bands) {
                        const top = y + hh*(1-band[0]-band[1]), bottom = y + hh*(1-band[0]);
                        const depth = tile.kind === "bar" ? 0 : Math.max(2,ww*.12)
                        c.beginPath(); c.moveTo(x,top);
                        c.bezierCurveTo(x,top+depth, x+ww,top+depth, x+ww,top);
                        c.lineTo(x+ww,bottom);
                        c.bezierCurveTo(x+ww,bottom+depth, x,bottom+depth, x,bottom);
                        c.closePath(); c.fillStyle = band[2]; c.fill(); c.strokeStyle="#45525d"; c.stroke();
                    }
                    if (tile.kind !== "bar") {
                        c.beginPath(); c.ellipse(x,y-ww*.08,ww,ww*.16); c.fillStyle="#657381"; c.fill(); c.stroke()
                    }
                }
                if (tile.diagram) {
                    pillar(w * .15,h * .08,tile.kind === "bar" ? w * .065 : w * .20,h * .80);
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
                    pillar(sx + ww * .09, sy + hh * .32, ww * .17, hh * .46);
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
                leftMargin: tile.diagram ? parent.width * .32 : 0
                right: parent.right
                bottom: parent.bottom
                bottomMargin: tile.diagram ? parent.height * .33 : 0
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
