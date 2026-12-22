# HeimTicker 0.14.1 – Android-Update

**Von 0.14.0:** Zuerst eine Komplettsicherung außerhalb der App ablegen. Die neue ARM64-APK als Update öffnen. App-ID und Signatur bleiben gleich. Nicht deinstallieren, keine Buchungen erneut importieren. Bei einer Signaturwarnung abbrechen und die Herkunft beider Pakete prüfen.

## Nur für ältere Versionen mit Testsignatur

**Stopp: Die bisherige App nicht löschen, bevor die Sicherung auf einem zweiten Gerät erfolgreich wiederhergestellt wurde.** Beim Wechsel von der bisherigen Testsignatur zur neuen Release-Signatur lehnt Android ein direktes Update ab. Die App-ID bleibt `de.tvlight.tvlight`. Eine Deinstallation löscht die lokalen App-Daten. Die Android-Gerätesicherung ist für HeimTicker deaktiviert.

## 1. In der bisherigen App sichern

1. In HeimTicker Positionen, Stückzahlen, Buchungen und Stichtagspreise für den späteren Vergleich notieren. Bei Bedarf Screenshots der Einstellungen und Startbildschirm-Widgets anfertigen. Persönliche Informationen nicht veröffentlichen.
2. **Einstellungen → Export → Komplettsicherung (JSON, optional mit Kennwort)** wählen. Nicht nur „Einstellungen“ oder CSV exportieren. Ein sicheres Kennwort zweimal eingeben und getrennt im Passwortmanager sichern. Ohne Kennwort ist eine verschlüsselte Sicherung nicht wiederherstellbar.
3. Die Datei `heimticker-sicherung_…_verschluesselt.json` in **Dokumente** außerhalb der App speichern. Über die Dateien-App kontrollieren, dass die Datei nicht leer ist. Eine zweite Kopie auf ein eigenes geschütztes Laufwerk übertragen. Keine Sicherung in Git, öffentliche Freigaben oder Chat einstellen. Bei mehr als 40 MiB nicht deinstallieren: Die App begrenzt die Importgröße.
4. Separat sichern: eigene Berichte und externe Dateien. Zugangsschlüssel der Kursanbieter sind **nicht** enthalten; vorab Zugriff auf die jeweiligen Konten sicherstellen. Heruntergeladene Kursreihen und Firmen-Caches können neu abgerufen werden müssen. CSV nur als Zusatzkopie verwenden; CSV-Dateien sind unverschlüsselt.

## 2. Sicherung vor der Deinstallation prüfen

Auf einem zweiten Gerät oder in einem separaten, leeren Benutzerprofil mit HeimTicker **Einstellungen → Import → Komplettsicherung (JSON, auch verschlüsselt)** wählen. „Bestand ersetzen?“ nur im leeren Testprofil bestätigen. Die JSON-Datei auswählen und das Kennwort eingeben. Die gemeldeten Positionen und Buchungen, Stückzahlen, Stichtagspreise, Diagramme und Einstellungen mit dem Original vergleichen. App schließen, erneut öffnen und nachprüfen.

**Bei einem Fehler, abweichenden Daten oder fehlender Testmöglichkeit die bisherige Installation behalten.** Keine erneuten Änderungen im Altbestand nach der Sicherung, sonst erneut exportieren und prüfen.

## 3. Wechsel auf dem bisherigen Gerät

1. Erst nach bestandener Probe die bisherige HeimTicker-Testversion deinstallieren. Nur die APK aus der freigegebenen Quelle mit passender SHA-256 verwenden. Die Datei für ARM64 ist nicht für jedes ältere Android-Gerät geeignet.
2. Neue APK öffnen und installieren. Gegebenenfalls die Installation aus dieser Quelle vorübergehend zulassen und diese Erlaubnis danach wieder entziehen. Bei einer Signaturwarnung nicht versuchen, die bestehende Installation zu überschreiben.
3. In der neuen App den Import aus Abschnitt 2 wiederholen. **Die Komplettsicherung ersetzt den Bestand, sie ergänzt ihn nicht.** Dieselben Buchungen nicht noch einmal als CSV importieren.
4. Bestände und Einstellungen nach einem Neustart kontrollieren. Anbieterzugänge wieder einrichten, Kurse aktualisieren und Startbildschirm-Widgets erneut hinzufügen. Die Sicherung aufbewahren. Bei Abweichungen nicht mit einer leeren Sicherung überschreiben.

Öffentlicher SHA-256-Fingerabdruck des neuen Signierzertifikats (nicht der Dateihash): `f0fbac5ceac158eaee7ab5c398be542d4539f6bccc2e9139bfd338668f34ce52`.