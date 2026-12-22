# Nutzungshinweise zu den Datenquellen

*Stand: 13.12.2026 · HeimTicker 0.11.0 · Entwurf, keine Rechtsberatung*

## Wie HeimTicker Daten bekommt

HeimTicker ist ein Programm, das auf deinem Gerät läuft. Es gibt **keinen Server von HeimTicker**, kein Konto und keinen gemeinsamen Zugang. Jeder Kurs, jede Suche und jede Händlerseite wird **von deinem Gerät aus** bei dem Anbieter abgerufen, den **du** eingerichtet hast. HeimTicker gibt keine Daten an Dritte weiter.

## Deine Verantwortung

Für jeden Anbieter gelten **dessen Nutzungsbedingungen**. Du richtest jeden Anbieter selbst ein und bestätigst, dass du die Bedingungen gelesen hast. Ob eine Nutzung erlaubt ist (z. B. privat, nicht kommerziell, ohne Weitergabe, ohne automatisierte Abfrage), entscheidet allein der jeweilige Anbieter. HeimTicker prüft das nicht für dich.

## Yahoo Finance

- Yahoo Finance ist voreingestellt, aber **nur eingeschaltet, wenn du es beim ersten Start oder unter Einstellungen › Datenquellen einrichtest**.
- Yahoo bietet keine offizielle Programmierschnittstelle für Privatpersonen an. Die Nutzungsbedingungen von Yahoo beschränken die Nutzung auf den persönlichen, nicht-kommerziellen Gebrauch und untersagen das Abrufen oder Sammeln von Daten mit **automatisierten Mitteln**. HeimTicker ruft Kurse automatisch ab (beim Start, alle 30 Minuten und auf Knopfdruck).
- Wenn du Yahoo einrichtest, tust du das **für dich persönlich und in eigener Verantwortung**.
- Yahoo kann den Zugang jederzeit ändern oder sperren. **Verlangt Yahoo künftig einen API-Schlüssel, muss dieser ggf. ergänzt werden** – das Feld dafür ist in den Einstellungen vorbereitet.

## Anbieter mit eigenem Schlüssel

EODHD, Alpha Vantage und Twelve Data brauchen einen **eigenen, persönlichen API-Schlüssel**, den du beim Anbieter beantragst. Die kostenlosen Zugänge sind begrenzt (Abrufe je Tag/Minute, Länge der Historie, Börsen) und meist nur für den persönlichen Gebrauch oder zum Ausprobieren gedacht. HeimTicker hält die bekannten Grenzen ein und legt nach „zu viele Abrufe“ (HTTP 429) eine wachsende Pause ein.

Die EZB-Referenzkurse für Wechselkurse kommen über frankfurter.dev (Open Source, ohne Schlüssel).

## Schlüssel

- Schlüssel liegen **nur auf diesem Gerät** im Schlüsselspeicher des Systems (Linux: libsecret mit KWallet oder GNOME-Schlüsselbund; Windows: Anmeldeinformationsverwaltung; Android: verschlüsselter Speicher).
- Schlüssel stehen **nie** in Sicherungen, Exporten, Protokollen oder Fehlermeldungen.
- Gibt es keinen Schlüsselspeicher, gilt ein Schlüssel nur bis zum Beenden von HeimTicker.

## Händlerseiten

HeimTicker enthält **keine voreingerichteten Händler**. Händlerprofile importierst du selbst oder trägst eigene Seiten ein. Viele Händler untersagen automatisierte Abrufe ihrer Seiten. HeimTicker liest eine Händlerseite nur **auf deinen Knopfdruck** und zeigt die gefundenen Preise vor dem Speichern zur Prüfung.

## Keine Anlageberatung

HeimTicker zeigt Daten der gewählten Anbieter ohne Gewähr für Richtigkeit, Vollständigkeit oder Aktualität. Nichts in HeimTicker ist eine Anlageberatung.
