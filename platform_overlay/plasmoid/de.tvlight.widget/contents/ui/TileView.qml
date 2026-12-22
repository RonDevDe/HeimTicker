// Zeichnet eine HeimTicker-Kachel aus dem Schnappschuss (Kennzahlen, Linien-Chart mit G/V-Balken, Zeilen).
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: view
    property var tile: null
    property bool compact: false
    property bool useStyle: true    // ab 0.5.1: Farben aus dem Widget-Stil der App
    spacing: Kirigami.Units.smallSpacing

    readonly property var st: useStyle && tile && tile.style ? tile.style : null
    readonly property color textColor: st ? st.text : Kirigami.Theme.textColor
    readonly property color secColor: st ? st.sec : Kirigami.Theme.disabledTextColor
    readonly property string layoutMode: st ? (st.layout || "STANDARD") : "STANDARD"
    readonly property bool noVisual: (st && st.showChart === false) || layoutMode === "ZEILEN" || layoutMode === "RASTER"

    function colorFor(up) {
        if (up === true) return st ? st.up : Kirigami.Theme.positiveTextColor
        if (up === false) return st ? st.down : Kirigami.Theme.negativeTextColor
        return secColor
    }

    // ab 0.8.0: Titel ein/aus, Titel- und Schriftgröße aus dem Widget-Stil der App
    readonly property bool showTitle: !st || st.showTitle !== false
    readonly property real ff: st && st.fontFactor ? st.fontFactor : 1.0
    readonly property real tf: st && st.titleFactor ? st.titleFactor : 1.0
    readonly property real smallPt: Kirigami.Theme.smallFont.pointSize * ff

    readonly property bool small: !tile || tile.size === "S"
    readonly property var chart: tile && tile.chart && !noVisual ? tile.chart : null
    readonly property bool chartTop: layoutMode === "CHARTOBEN"

    Loader {
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.gridUnit * (view.compact ? 5 : 8)
        active: view.chartTop && view.chart !== null && !view.small
        visible: active
        sourceComponent: chartComponent
    }

    PlasmaComponents.Label {

        textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
        Layout.fillWidth: true
        visible: view.showTitle
        text: view.tile ? view.tile.title : ""
        elide: Text.ElideRight
        color: view.secColor
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * view.ff * view.tf
    }
    PlasmaComponents.Label {
        textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
        Layout.fillWidth: true
        text: view.tile ? view.tile.headline : "–"
        font.pointSize: Kirigami.Theme.defaultFont.pointSize * (view.compact ? 1.4 : 1.8) * view.ff
        font.bold: true
        color: view.textColor
        elide: Text.ElideRight
    }
    PlasmaComponents.Label {
        textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
        Layout.fillWidth: true
        visible: text.length > 0
        text: view.tile ? view.tile.sub : ""
        color: view.tile ? view.colorFor(view.tile.up) : Kirigami.Theme.disabledTextColor
        elide: Text.ElideRight
        font.pointSize: view.smallPt
    }

    Loader {
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.gridUnit * (view.compact ? 5 : 8)
        active: !view.chartTop && view.chart !== null && !view.small
        visible: active
        sourceComponent: chartComponent
    }

    // Linien-Chart (Wert, Invest, Verkäufe bzw. Kurs) und darunter Gewinn/Verlust-Balken
    Component {
      id: chartComponent
      Canvas {
        id: chartCanvas
        property var data: view.chart
        onDataChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var c = data
            if (!c || !c.lines || c.lines.length === 0) return
            var bars = c.bars
            var hasBars = bars && bars.length > 0
            var lineH = hasBars ? height * 0.65 : height
            var lo = Number.MAX_VALUE, hi = -Number.MAX_VALUE, n = 0
            for (var k = 0; k < c.lines.length; k++) {
                n = Math.max(n, c.lines[k].length)
                for (var i = 0; i < c.lines[k].length; i++) {
                    if (c.lines[k][i] === null) continue
                    lo = Math.min(lo, c.lines[k][i]); hi = Math.max(hi, c.lines[k][i])
                }
            }
            if (n < 2) return
            if (hi === lo) { hi += 1; lo -= 1 }
            ctx.strokeStyle = Qt.rgba(0.5, 0.5, 0.5, 0.25)
            ctx.lineWidth = 1
            for (var g = 0; g <= 3; g++) {
                var gy = 2 + (lineH - 4) * g / 3
                ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(width, gy); ctx.stroke()
            }
            for (var k2 = c.lines.length - 1; k2 >= 0; k2--) {
                var l = c.lines[k2]
                ctx.strokeStyle = (c.lines.length === 1 && view.st) ? view.st.accent
                    : ((c.colors && c.colors[k2]) ? c.colors[k2] : Kirigami.Theme.highlightColor)
                ctx.lineWidth = k2 === 0 ? 2 : 1.5
                ctx.beginPath()
                var started = false
                for (var j = 0; j < l.length; j++) {
                    if (l[j] === null) { started = false; continue }
                    var x = 2 + (width - 4) * j / (n - 1)
                    var y = (lineH - 4) - (l[j] - lo) / (hi - lo) * (lineH - 8)
                    if (!started) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                    started = true
                }
                ctx.stroke()
            }
            if (hasBars) {
                var top = lineH + 6, bh = height - top - 2
                var bLo = 0, bHi = 0
                for (var b = 0; b < bars.length; b++) { bLo = Math.min(bLo, bars[b]); bHi = Math.max(bHi, bars[b]) }
                if (bHi === bLo) bHi = bLo + 1
                var zeroY = top + bHi / (bHi - bLo) * bh
                ctx.strokeStyle = Qt.rgba(0.5, 0.5, 0.5, 0.4)
                ctx.beginPath(); ctx.moveTo(0, zeroY); ctx.lineTo(width, zeroY); ctx.stroke()
                var bw = Math.max(2, width / bars.length * 0.7)
                for (var b2 = 0; b2 < bars.length; b2++) {
                    var v = bars[b2]
                    var bx = (width - bw) * b2 / Math.max(1, bars.length - 1)
                    var by = top + (bHi - v) / (bHi - bLo) * bh
                    ctx.fillStyle = view.colorFor(v >= 0)
                    if (v >= 0) ctx.fillRect(bx, by, bw, zeroY - by)
                    else ctx.fillRect(bx, zeroY, bw, by - zeroY)
                }
            }
        }
      }
    }

    // Kleiner Verlauf für Kacheln ohne Chart
    Canvas {
        id: spark
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.gridUnit * 2.5
        visible: view.chart === null && !view.noVisual && !view.small && view.tile && view.tile.spark && view.tile.spark.length > 1
        property var values: view.tile && view.tile.spark ? view.tile.spark : []
        onValuesChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var v = values
            if (!v || v.length < 2) return
            var lo = Math.min.apply(null, v), hi = Math.max.apply(null, v)
            if (hi === lo) { hi += 1; lo -= 1 }
            ctx.strokeStyle = view.colorFor(view.tile ? view.tile.up : null)
            ctx.lineWidth = 2
            ctx.beginPath()
            for (var i = 0; i < v.length; i++) {
                var x = 2 + (width - 4) * i / (v.length - 1)
                var y = height - 2 - (v[i] - lo) / (hi - lo) * (height - 4)
                if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
            }
            ctx.stroke()
        }
    }

    // Raster: zwei Werte je Zeile mit Veränderung
    GridLayout {
        Layout.fillWidth: true
        visible: view.layoutMode === "RASTER" && !view.small
        columns: 2
        columnSpacing: Kirigami.Units.largeSpacing
        Repeater {
            model: view.layoutMode === "RASTER" && view.tile && !view.small ? view.tile.rows.slice(0, 12) : []
            delegate: RowLayout {
                Layout.fillWidth: true
                PlasmaComponents.Label {
                    textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
                    Layout.fillWidth: true
                    text: modelData.label
                    elide: Text.ElideRight
                    color: view.textColor
                    font.pointSize: view.smallPt
                }
                PlasmaComponents.Label {
                    textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
                    text: modelData.change || ""
                    color: view.colorFor(modelData.up)
                    font.pointSize: view.smallPt
                }
            }
        }
    }

    Repeater {
        model: view.tile && !view.small && view.layoutMode !== "RASTER" ? view.tile.rows.slice(0, view.chart !== null ? 3 : (view.compact ? 5 : 10)) : []
        delegate: RowLayout {
            Layout.fillWidth: true
            PlasmaComponents.Label {
                textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
                Layout.fillWidth: true
                text: modelData.label
                elide: Text.ElideRight
                color: view.textColor
                font.pointSize: view.smallPt
            }
            PlasmaComponents.Label {
                textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
                text: modelData.value
                color: view.textColor
                font.pointSize: view.smallPt
            }
            PlasmaComponents.Label {
                textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
                visible: modelData.change && modelData.change.length > 0
                text: modelData.change || ""
                color: view.colorFor(modelData.up)
                font.pointSize: view.smallPt
            }
        }
    }
}
