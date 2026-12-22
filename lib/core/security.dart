// Sicherheitshelfer (ab 0.7.1, Sicherheitsprüfung vom 02.12.2026).
// Reine Funktionen bis auf restrictToOwner; Tests in test/security_test.dart.

import 'dart:io';

/// Größte Antwort, die die App von einer Seite oder einem Dienst annimmt (Schutz vor Speicherüberlauf).
const maxDownloadBytes = 8 * 1024 * 1024;

/// Ab 0.10.0: Geschäftszahlen großer Firmen (SEC companyfacts, ESEF xBRL-JSON) und Berichte als PDF
/// sind größer als 8 MB. Die höhere Grenze gilt nur für diese Anbieter bzw. für das Speichern eines PDF.
const largeDownloadBytes = 40 * 1024 * 1024;
const largeDataHosts = {'data.sec.gov', 'filings.xbrl.org'};

/// Nur http- und https-Adressen nach außen öffnen. Nachrichten-Links stammen aus fremden Feeds;
/// andere Schemata (file:, intent:, javascript:, smb: …) werden nicht an das System gereicht.
Uri? safeWebUri(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || u.host.isEmpty) return null;
  if (u.scheme != 'https' && u.scheme != 'http') return null;
  return u;
}

/// Börsenkürzel für Abrufe und den Online-Chart: nur Buchstaben, Ziffern und . ^ = _ - : &
/// (z. B. GC=F, ^GDAXI, BRK-B, 0700.HK, XETR:SAP); höchstens 40 Zeichen.
String safeSymbol(String s) {
  final t = s.trim().replaceAll(RegExp(r'[^A-Za-z0-9.^=_\-:&]'), '');
  return t.length > 40 ? t.substring(0, 40) : t;
}

/// JSON, das in einem HTML-<script>-Block steht: < > & maskieren, damit ein Wert kein
/// "</script>" schließen und eigenen Code einschleusen kann.
String jsonForScript(String json) =>
    json.replaceAll('<', r'\u003c').replaceAll('>', r'\u003e').replaceAll('&', r'\u0026');

/// Zeichen aus einer HTML-Entität (&#…; oder &#x…;). Ungültige oder zu große Werte ergeben
/// das Ersatzzeichen statt eines Absturzes beim Einlesen fremder Seiten und Feeds.
String charFromCode(String digits, {int radix = 10}) {
  final n = digits.length > 8 ? null : int.tryParse(digits, radix: radix);
  if (n == null || n <= 0 || n > 0x10FFFF || (n >= 0xD800 && n <= 0xDFFF)) return '�';
  return String.fromCharCode(n);
}

final _negativeNumber = RegExp(r'^-\d[\d.,]*$');

/// Schutz vor Formel-Einschleusung (CSV-Injection): Zellen, die mit = + - @ Tab oder CR
/// beginnen, bekommen ein vorangestelltes ' – Excel und LibreOffice zeigen sie dann als Text.
/// Negative Zahlen wie "-12,50" bleiben unverändert.
String csvSafeCell(String v) {
  if (v.isEmpty) return v;
  final c = v[0];
  if (c == '=' || c == '+' || c == '@' || c == '\t' || c == '\r') return "'$v";
  if (c == '-' && !_negativeNumber.hasMatch(v)) return "'$v";
  return v;
}

/// Gegenstück beim Einlesen eigener CSV-Dateien.
String csvUnprotect(String v) =>
    v.length > 1 && v[0] == "'" && '=+-@\t\r'.contains(v[1]) ? v.substring(1) : v;

final _secretParam = RegExp(r'((?:token|apikey|api_key)=)[^&\s]+', caseSensitive: false);

/// API-Schlüssel aus Fehlermeldungen entfernen (Meldungen des HTTP-Pakets enthalten die Adresse).
String redactSecrets(String s) {
  var out = s.replaceAllMapped(_secretParam, (m) => '${m.group(1)}***');
  // ab 0.11.0: bekannte Schlüssel auch ohne Parameternamen entfernen (Kopfzeilen, Pfade, Fehlertexte)
  for (final k in _secrets) {
    if (k.length >= 6) out = out.replaceAll(k, '***');
  }
  return out;
}

final _secrets = <String>{};

/// Ab 0.11.0: Schlüssel bekannt machen, damit [redactSecrets] ihn überall entfernt.
void registerSecret(String value) {
  final v = value.trim();
  if (v.length >= 6) _secrets.add(v);
}

/// Dateiendung eines gewählten Bildes: nur Buchstaben und Ziffern, sonst "jpg".
String safeImageExt(String? ext) {
  final e = (ext ?? '').toLowerCase();
  return RegExp(r'^[a-z0-9]{1,5}$').hasMatch(e) ? e : 'jpg';
}

final _restricted = <String>{};

/// Linux/macOS: Ordner nur für den eigenen Benutzer (700), Datei 600. Einmal je Pfad und Programmstart.
/// Portfolio, Buchungen und API-Schlüssel sind so für andere Benutzer des Rechners nicht lesbar.
void restrictToOwner(String path, {bool directory = false}) {
  if (!(Platform.isLinux || Platform.isMacOS)) return;
  if (!_restricted.add(path)) return;
  try {
    Process.runSync('chmod', [directory ? '700' : '600', path]);
  } catch (_) {}
}

/// Ab 0.10.0: sicherer Dateiname für gespeicherte Berichte (keine Pfadtrenner, kein führender Punkt).
String safeFileName(String name) {
  var n = name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_').trim();
  while (n.startsWith('.')) {
    n = n.substring(1);
  }
  if (n.length > 120) n = n.substring(n.length - 120);
  return n.isEmpty ? 'datei' : n;
}
