# Händlerprofile – Format und Beispiele

Diese Dateien liegen **nur im Quellcode**. Sie werden nicht in die Pakete (RPM, DEB, AppImage, APK, Windows) gebaut; `tool/check_package.sh` prüft das beim Bau.

HeimTicker enthält keine voreingerichteten Händler. Wer Händlerpreise abrufen möchte, legt ein Profil an und importiert es unter **Einstellungen › Datenquellen › Händlerprofil importieren**. Importierte Profile sind zunächst ausgeschaltet; vor dem ersten Abruf erscheint ein Hinweis auf die Nutzungsbedingungen des Händlers.

| Datei | Inhalt |
|---|---|
| `muster-leer.json` | leeres Muster zum Ausfüllen (auch in der App unter „Leeres Muster speichern“) |
| `beispiel-fiktiv.json` | fiktiver Händler mit example.com-Adressen, nur zur Veranschaulichung |

## Felder

| Feld | Pflicht | Regeln |
|---|---|---|
| `format` | ja | genau `heimticker-haendlerprofil-1` |
| `name` | ja | höchstens 80 Zeichen |
| `website`, `terms` | nein | nur `https://`; `terms` = Link zu den Nutzungsbedingungen (empfohlen) |
| `note` | nein | freier Text |
| `pages[]` | – | höchstens 50; `name`, `url` (nur https), `metal` (GOLD, SILBER, PLATIN, PALLADIUM, KUPFER), `buyPage` (true = Seite zeigt Ankaufspreise) |
| `products[]` | – | höchstens 200; `metal`, `label`, `fineGrams` (0–100000) – Stückelungen erscheinen in der Händlerpreis-Tabelle |

Datei höchstens 256 KB. Für Abrufe gelten die Bedingungen des Händlers; viele untersagen automatisierte Abrufe.
