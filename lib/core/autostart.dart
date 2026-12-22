// Linux (ab 0.5.1): Mini-Fenster beim Anmelden starten – für Desktops ohne KDE-Plasmoid
// (Cinnamon/Linux Mint, GNOME/Ubuntu und Fedora, XFCE). XDG-Autostart wird von allen unterstützt.

import 'dart:io';

const autostartFileName = 'heimticker-mini.desktop';
const legacyAutostartFileName = 'hometicker-mini.desktop'; // bis 0.5.1

String? autostartPath([String name = autostartFileName]) {
  final env = Platform.environment;
  final base = env['XDG_CONFIG_HOME'] ?? (env['HOME'] == null ? null : '${env['HOME']}/.config');
  return base == null ? null : '$base/autostart/$name';
}

/// Startbefehl: im AppImage dessen Pfad, sonst das installierte Programm.
String autostartExec() {
  final appImage = Platform.environment['APPIMAGE'];
  if (appImage != null && appImage.isNotEmpty) return '"$appImage" --mini';
  final exe = Platform.resolvedExecutable;
  if (exe.startsWith('/opt/heimticker/')) return 'heimticker --mini';
  return '"$exe" --mini';
}

String autostartDesktopEntry() => '''[Desktop Entry]
Type=Application
Name=HeimTicker – Mini
Comment=Kompaktes Fenster mit den Kacheln eines Dashboards
Exec=${autostartExec()}
Icon=heimticker
Terminal=false
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=10
''';

bool autostartEnabled() {
  final p = autostartPath(), old = autostartPath(legacyAutostartFileName);
  return (p != null && File(p).existsSync()) || (old != null && File(old).existsSync());
}

/// Schaltet den Autostart; liefert eine Fehlermeldung oder null.
String? setAutostart(bool on) {
  if (!Platform.isLinux) return 'Nur unter Linux verfügbar.';
  final p = autostartPath();
  if (p == null) return 'HOME ist nicht gesetzt.';
  try {
    final old = autostartPath(legacyAutostartFileName);
    if (old != null && File(old).existsSync()) File(old).deleteSync(); // alter Eintrag (HeimTicker)
    final f = File(p);
    if (on) {
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(autostartDesktopEntry());
    } else if (f.existsSync()) {
      f.deleteSync();
    }
    return null;
  } catch (e) {
    return '$e';
  }
}
