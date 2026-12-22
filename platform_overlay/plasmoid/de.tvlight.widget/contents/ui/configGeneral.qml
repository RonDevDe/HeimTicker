import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as P5Support

KCM.SimpleKCM {
    id: page

    property string cfg_mode
    property string cfg_modeDefault: "tile"
    property string cfg_tileId
    property string cfg_tileIdDefault: ""
    property string cfg_dashboardId
    property string cfg_dashboardIdDefault: ""
    property alias cfg_appStyle: styleBox.checked
    property bool cfg_appStyleDefault: true
    property alias cfg_filePath: pathField.text
    property string cfg_filePathDefault: ""

    property var tiles: []
    property var dashboards: []

    // ab 0.7.1: Pfad in einfache Anführungszeichen – $(…), `…` und $VAR im Pfad werden nicht ausgeführt.
    function shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    function command() {
        var p = pathField.text
        if (p && p.length > 0) return "cat " + shellQuote(p)
        return "cat \"${XDG_DATA_HOME:-$HOME/.local/share}/hometicker/widgets.json\""
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        connectedSources: []
        onNewData: function (source, data) {
            disconnectSource(source)
            var tl = [], dl = []
            try {
                var j = JSON.parse(data["stdout"])
                for (var i = 0; i < j.tiles.length; i++) {
                    tl.push({ id: j.tiles[i].id, title: j.tiles[i].title + " (" + j.tiles[i].type + ")" })
                }
                var ds = j.dashboards || []
                for (var d = 0; d < ds.length; d++) dl.push({ id: ds[d].id, title: ds[d].name })
            } catch (e) {}
            page.tiles = tl
            page.dashboards = dl
            var ti = 0
            for (var k = 0; k < tl.length; k++) if (tl[k].id === page.cfg_tileId) ti = k + 1
            tileCombo.currentIndex = ti
            var di = 0
            for (var m = 0; m < dl.length; m++) if (dl[m].id === page.cfg_dashboardId) di = m + 1
            dashCombo.currentIndex = di
        }
    }

    Component.onCompleted: exec.connectSource(command())

    Kirigami.FormLayout {
        QQC2.RadioButton {
            Kirigami.FormData.label: "Anzeige:"
            text: "Eine Kachel"
            checked: page.cfg_mode !== "dashboard"
            onToggled: if (checked) page.cfg_mode = "tile"
        }
        QQC2.RadioButton {
            text: "Ganzes Dashboard"
            checked: page.cfg_mode === "dashboard"
            onToggled: if (checked) page.cfg_mode = "dashboard"
        }
        QQC2.ComboBox {
            id: tileCombo
            Kirigami.FormData.label: "Kachel:"
            enabled: page.cfg_mode !== "dashboard"
            model: ["Erste Kachel (automatisch)"].concat(page.tiles.map(function (t) { return t.title }))
            onActivated: page.cfg_tileId = currentIndex === 0 ? "" : page.tiles[currentIndex - 1].id
        }
        QQC2.ComboBox {
            id: dashCombo
            Kirigami.FormData.label: "Dashboard:"
            enabled: page.cfg_mode === "dashboard"
            model: ["Erstes Dashboard (automatisch)"].concat(page.dashboards.map(function (d) { return d.title }))
            onActivated: page.cfg_dashboardId = currentIndex === 0 ? "" : page.dashboards[currentIndex - 1].id
        }
        QQC2.Label {
            text: "Widgets und Dashboards legst du in HeimTicker unter Einstellungen › Widgets an (Widget-Editor mit Vorschau)."
            opacity: 0.7
        }
        QQC2.CheckBox {
            id: styleBox
            Kirigami.FormData.label: "Darstellung:"
            text: "Farben, Deckkraft und Anordnung aus der App"
        }
        QQC2.TextField {
            id: pathField
            Kirigami.FormData.label: "Datei (optional):"
            placeholderText: "~/.local/share/hometicker/widgets.json"
            onEditingFinished: exec.connectSource(page.command())
        }
    }
}
