// HeimTicker-Plasmoid für KDE Plasma 6: zeigt eine Kachel oder ein ganzes Dashboard
// aus ~/.local/share/hometicker/widgets.json. Die App rechnet, das Plasmoid zeichnet nur.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property var tiles: []          // anzuzeigende Kacheln (eine oder alle eines Dashboards)
    property string stamp: ""
    property string error: ""

    preferredRepresentation: fullRepresentation
    // Ab 0.5.1: mit „Stil aus der App“ zeichnet jede Kachel ihren eigenen Hintergrund (Farbe, Deckkraft).
    Plasmoid.backgroundHints: Plasmoid.configuration.appStyle
        ? PlasmaCore.Types.NoBackground
        : (PlasmaCore.Types.DefaultBackground | PlasmaCore.Types.ConfigurableBackground)

    // ab 0.7.1: Pfad in einfache Anführungszeichen – $(…), `…` und $VAR im Pfad werden nicht ausgeführt.
    function shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    function sourceCommand() {
        var p = Plasmoid.configuration.filePath
        if (p && p.length > 0) {
            return "cat " + shellQuote(p)
        }
        return "cat \"${XDG_DATA_HOME:-$HOME/.local/share}/hometicker/widgets.json\""
    }

    function reload() {
        exec.connectSource(sourceCommand())
    }

    function parse(text) {
        try {
            var j = JSON.parse(text)
            stamp = j.updatedLabel || ""
            var byId = {}
            for (var i = 0; i < j.tiles.length; i++) byId[j.tiles[i].id] = j.tiles[i]
            var out = []
            if (Plasmoid.configuration.mode === "dashboard") {
                var dash = null
                var ds = j.dashboards || []
                for (var d = 0; d < ds.length; d++) {
                    if (ds[d].id === Plasmoid.configuration.dashboardId) dash = ds[d]
                }
                if (!dash && ds.length > 0) dash = ds[0]
                if (dash) {
                    for (var t = 0; t < dash.tileIds.length; t++) {
                        if (byId[dash.tileIds[t]]) out.push(byId[dash.tileIds[t]])
                    }
                }
            } else {
                var wanted = byId[Plasmoid.configuration.tileId]
                if (wanted) out.push(wanted)
                else if (j.tiles.length > 0) out.push(j.tiles[0])
            }
            tiles = out
            error = out.length > 0 ? "" : "Keine Kacheln – in HeimTicker unter Einstellungen › Widgets anlegen"
        } catch (e) {
            tiles = []
            error = "Noch keine Daten – HeimTicker einmal starten"
        }
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function (source, data) {
            disconnectSource(source)
            root.parse(data["stdout"])
        }
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.reload()
    }

    Connections {
        target: Plasmoid.configuration
        function onTileIdChanged() { root.reload() }
        function onFilePathChanged() { root.reload() }
        function onModeChanged() { root.reload() }
        function onDashboardIdChanged() { root.reload() }
    }

    fullRepresentation: ColumnLayout {
        // ab 0.8.0: eine Kachel → Startgröße aus der Rastergröße der App (Spalten × Zeilen, Zelle ≈ 5 × 4,4 Rastereinheiten)
        readonly property var cellsWH: root.tiles.length === 1 && root.tiles[0].style && root.tiles[0].style.cells
                                       ? String(root.tiles[0].style.cells).split("x") : null
        Layout.minimumWidth: Kirigami.Units.gridUnit * 9
        Layout.minimumHeight: Kirigami.Units.gridUnit * 4
        Layout.preferredWidth: cellsWH ? Kirigami.Units.gridUnit * 5 * Number(cellsWH[0]) : Kirigami.Units.gridUnit * 18
        Layout.preferredHeight: cellsWH ? Kirigami.Units.gridUnit * 4.4 * Number(cellsWH[1])
                                        : Kirigami.Units.gridUnit * (Plasmoid.configuration.mode === "dashboard" ? 28 : 14)
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents.Label {

            textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
            Layout.fillWidth: true
            visible: root.error.length > 0
            text: root.error
            wrapMode: Text.WordWrap
            opacity: 0.7
        }

        QQC2.ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.tiles.length > 0
            contentWidth: availableWidth

            ColumnLayout {
                width: scroll.availableWidth
                spacing: Kirigami.Units.largeSpacing
                Repeater {
                    model: root.tiles
                    delegate: Rectangle {
                        readonly property var st: Plasmoid.configuration.appStyle && modelData.style ? modelData.style : null
                        readonly property real pad: st ? Kirigami.Units.largeSpacing : 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: tv.implicitHeight + 2 * pad
                        radius: Kirigami.Units.gridUnit * 0.8
                        color: st ? Qt.rgba(parseInt(st.bg.substr(1, 2), 16) / 255, parseInt(st.bg.substr(3, 2), 16) / 255,
                                            parseInt(st.bg.substr(5, 2), 16) / 255, st.alpha) : "transparent"
                        TileView {
                            id: tv
                            x: parent.pad
                            y: parent.pad
                            width: parent.width - 2 * parent.pad
                            tile: modelData
                            useStyle: Plasmoid.configuration.appStyle
                            compact: root.tiles.length > 1
                        }
                    }
                }
            }
        }

        PlasmaComponents.Label {

            textFormat: Text.PlainText // ab 0.7.1: Schlagzeilen aus fremden Feeds nie als HTML
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            text: root.stamp
            opacity: 0.6
            font.pointSize: Kirigami.Theme.smallFont.pointSize
        }
    }
}
