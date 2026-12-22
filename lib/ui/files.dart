// Datei-Dialoge für Import und Export (Linux, Windows, Android).
// Ab 0.7.2 mit file_picker 13: statische Methoden, Dateiinhalt über readAsBytes(), Speichern schreibt
// das Paket selbst (unter Linux über das Desktop-Portal statt zenity/kdialog).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../core/security.dart';

/// Größte Datei, die die App einliest (CSV, Sicherung, Händlerseite, Bild).
const _maxPickBytes = 40 * 1024 * 1024;

Future<String?> saveTextFile(String fileName, String text) =>
    saveBytesFile(fileName, Uint8List.fromList(utf8.encode(text)));

String _mimeFor(String fileName) {
  final n = fileName.toLowerCase();
  if (n.endsWith('.pdf')) return 'application/pdf';
  if (n.endsWith('.csv')) return 'text/csv';
  if (n.endsWith('.json')) return 'application/json';
  if (n.endsWith('.txt')) return 'text/plain';
  return 'application/octet-stream';
}

/// Datei speichern (CSV, JSON, PDF). Liefert den Pfad (Linux/Windows) bzw. den Namen (Android) oder null.
Future<String?> saveBytesFile(String fileName, Uint8List bytes) async {
  final uri = await FilePicker.saveFile(
    dialogTitle: 'Speichern unter',
    fileName: fileName,
    bytes: bytes,
    mimeType: _mimeFor(fileName),
  );
  if (uri == null) return null;
  return uri.scheme == 'file' ? uri.toFilePath() : fileName;
}

Future<Uint8List?> _readPicked(PlatformFile? f) async {
  if (f == null) return null;
  final len = await f.length();
  if (len != null && len > _maxPickBytes) throw Exception('Datei zu groß (über 40 MB): ${f.name}');
  return f.readAsBytes();
}

Future<String?> pickTextFile(List<String> extensions) async {
  // Android kennt viele Endungen (csv, json) nicht als Dateityp – dort alle Dateien zeigen.
  final mobile = Platform.isAndroid || Platform.isIOS;
  final f = await FilePicker.pickFile(
    dialogTitle: 'Datei wählen',
    type: mobile ? FileType.any : FileType.custom,
    allowedExtensions: mobile ? null : extensions,
  );
  final bytes = await _readPicked(f);
  if (bytes == null) return null;
  return utf8.decode(bytes, allowMalformed: true);
}

/// Bild wählen (eigener Hintergrund); liefert Bytes und Dateiendung.
Future<(Uint8List, String)?> pickImageFile() async {
  final f = await FilePicker.pickFile(dialogTitle: 'Bild wählen', type: FileType.image);
  final bytes = await _readPicked(f);
  if (bytes == null) return null;
  return (bytes, safeImageExt(f!.extension));
}

/// Ab 0.10.0: beliebige Datei wählen (z. B. Geschäftsbericht als PDF); liefert Bytes und Dateinamen.
Future<(Uint8List, String)?> pickBinaryFile(List<String> extensions) async {
  final mobile = Platform.isAndroid || Platform.isIOS;
  final f = await FilePicker.pickFile(
    dialogTitle: 'Datei wählen',
    type: mobile ? FileType.any : FileType.custom,
    allowedExtensions: mobile ? null : extensions,
  );
  final bytes = await _readPicked(f);
  if (bytes == null) return null;
  return (bytes, f!.name);
}
