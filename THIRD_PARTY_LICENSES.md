# HeimTicker – Fremdkomponenten und Lizenzen

HeimTicker selbst steht unter der **GNU General Public License, Version 3 oder später** (GPL-3.0-or-later),
siehe `LICENSE`. Die folgenden Fremdkomponenten sind in der App enthalten und stehen unter ihren eigenen
Lizenzen. Alle sind mit GPL-3.0 vereinbar.

Stand: 02.12.2026, HeimTicker 0.7.2. Die genauen Versionen stehen nach dem Bau in `pubspec.lock`; die
vollständigen Lizenztexte aller eingebauten Dart- und Flutter-Pakete und der Flutter-Engine erzeugt Flutter
beim Bau automatisch (Datei `data/flutter_assets/NOTICES.Z` im Programmordner).

## Direkt eingebunden

| Komponente | Zweck | Hersteller / Owner | Lizenz | Quellcode |
| --- | --- | --- | --- | --- |
| Flutter SDK, flutter_localizations | Oberfläche, Laufzeit, deutsche Formate | Google LLC / The Flutter Authors | BSD-3-Clause | https://github.com/flutter/flutter |
| Dart SDK | Sprache, Laufzeit | Google LLC / The Dart project authors | BSD-3-Clause | https://github.com/dart-lang/sdk |
| http | Abrufe von Kursen, Nachrichten, Händlerseiten | Google / Dart-Team | BSD-3-Clause | https://github.com/dart-lang/http |
| path_provider, url_launcher, webview_flutter | Datenordner, Links, eingebetteter Chart | Google / The Flutter Authors | BSD-3-Clause | https://github.com/flutter/packages |
| fl_chart | Diagramme | Iman Khoshabi (imaNNeo) | MIT | https://github.com/imaNNeo/fl_chart |
| file_picker (ab 0.7.2 Version 13) | Dateiauswahl | Miguel Ruivo; gepflegt unter vicajilau/flutter_file_picker | MIT | https://github.com/vicajilau/flutter_file_picker |
| home_widget | Android-Widget | Anton Borries (ABausG) | BSD-3-Clause | https://github.com/ABausG/home_widget |
| window_manager | Fenstersteuerung Desktop | LiJianying (LeanFlutter) | MIT | https://github.com/leanflutter/window_manager |
| pdf | PDF-Berichte | David Pham-Van (DavBfr) | Apache-2.0 | https://github.com/DavBfr/dart_pdf |
| pointycastle (ab 0.9.0) | Sicherung mit Kennwort (AES-256-GCM, PBKDF2) | Legion of the Bouncy Castle Inc. / bcgit | MIT | https://github.com/bcgit/pc-dart |
| flutter_secure_storage (ab 0.11.0) | API-Schlüssel im Schlüsselspeicher der Plattform | German Saprykin / juliansteenbakker | BSD-3-Clause | https://github.com/juliansteenbakker/flutter_secure_storage |

## Indirekt mitgeliefert (Auswahl)

| Komponente | über | Hersteller / Owner | Lizenz | Quellcode |
| --- | --- | --- | --- | --- |
| dbus | file_picker (Linux) | Canonical Ltd. | MPL-2.0 | https://github.com/canonical/dbus.dart |
| archive, image | pdf | Brendan Duncan | MIT | https://github.com/brendan-duncan |
| barcode | pdf | David Pham-Van | Apache-2.0 | https://github.com/DavBfr/dart_barcode |
| qr | pdf | Dart-QR-Autoren | BSD-3-Clause | https://github.com/kevmoo/qr.dart |
| bidi | pdf | Mahdi K. Fard (xclud) | MIT | https://github.com/xclud/dart_bidi |
| xml | pdf | Lukas Renggli | MIT | https://github.com/renggli/dart-xml |
| vector_math | pdf, fl_chart | Google | BSD-3-Clause (Teile zlib) | https://github.com/google/vector_math.dart |
| equatable | fl_chart | Felix Angelov | MIT | https://github.com/felangel/equatable |
| nativeapi / screen_retriever | window_manager | LiJianying (LeanFlutter) | MIT | https://github.com/libnativeapi/nativeapi-flutter |
| crypto, meta, path, ffi, collection, convert u. a. | mehrere | Google / Dart-Team | BSD-3-Clause | https://github.com/dart-lang/core |
| Engine-Bibliotheken (Skia, HarfBuzz, ICU, FreeType, zlib, libpng, BoringSSL) | Flutter | jeweilige Projekte | BSD, MIT, ICU, zlib, FreeType | siehe `NOTICES` |

## Schrift, Symbole, Plattformteile

| Komponente | Hersteller / Owner | Lizenz | Quelle |
| --- | --- | --- | --- |
| Liberation Sans (PDF-Berichte) | Red Hat, Inc.; Daten © 2010 Google (Arimo) | SIL OFL 1.1 (Text: `LICENSE-OFL.txt`) | https://github.com/liberationfonts/liberation-fonts |
| Material Icons | Google | Apache-2.0 | https://github.com/google/material-design-icons |
| AndroidX, Kotlin-Standardbibliothek (nur Android) | Google; JetBrains | Apache-2.0 | https://android.googlesource.com, https://github.com/JetBrains/kotlin |

Nicht enthalten, sondern vom System geladen: GTK 3, GLib, glibc (LGPL-2.1+), xdg-desktop-portal, KDE Plasma.

Logo und Hintergrundbilder (Wald & See, Berge, Golden Gate bei Sonnenuntergang) sind eigene Zeichnungen für HeimTicker.

## Online-Dienste

Yahoo Finance, Google News, Finnhub, Alpha Vantage, TradingView und die Händlerseiten (pro aurum, Ophirum,
gold.de) sind keine Bestandteile der App. Für ihre Nutzung gelten die Bedingungen der Anbieter; Kurs- und
Nachrichtenabrufe sind für die private Nutzung gedacht. EZB-Wechselkurse (über die Frankfurter API) und
SEC-EDGAR-Daten sind frei nutzbar.
