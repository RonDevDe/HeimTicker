# RPM für Fedora (KDE). Baut nicht selbst, sondern verpackt das Ergebnis von "flutter build linux".
# Der Dateiname der Desktop-Datei (de.tvlight.tvlight) ist die interne App-ID; sie bleibt, damit
# Datenordner und Fensterzuordnung aus früheren Versionen erhalten bleiben.
%global debug_package %{nil}
%global __strip /bin/true
%define _build_id_links none
%global __provides_exclude_from ^/opt/heimticker/.*$
%global __requires_exclude ^(libflutter_linux_gtk|libapp|lib.*_plugin)\\.so.*$

Name:           heimticker
Version:        %{tvl_version}
Release:        1%{?dist}
Summary:        HeimTicker – Kurse, Listen, Portfolio-Verlauf und Berichte (lokal)
License:        GPL-3.0-or-later AND BSD-3-Clause AND MIT AND Apache-2.0 AND MPL-2.0 AND OFL-1.1
URL:            https://example.invalid/heimticker
Source0:        heimticker-%{version}-bundle.tar.gz
ExclusiveArch:  x86_64 aarch64
Requires:       gtk3
# ab 0.11.0: Schlüsselspeicher für API-Schlüssel (flutter_secure_storage); KWallet oder GNOME-Schlüsselbund stellt den Dienst
Requires:       libsecret
Requires:       libGLESv2.so.2()(64bit)
Requires:       libEGL.so.1()(64bit)
# ab 0.7.2: Dateidialog über das Desktop-Portal (file_picker 13) statt kdialog/zenity
Recommends:     xdg-desktop-portal
# Ersetzt die frühere Paketbezeichnung
Obsoletes:      tvlight < 0.4.2
Provides:       tvlight = %{version}-%{release}
# ab 0.6.0: HomeTicker heißt HeimTicker – altes Paket wird beim Installieren ersetzt
Obsoletes:      hometicker < 0.6.0
Provides:       hometicker = %{version}-%{release}

%description
HeimTicker ist eine lokale App für Kurse, Listen, Portfolio-Verlauf seit Erstkauf, Nachrichten,
Analysen und die Bewertung von Gold- und Silberprodukten. Enthält das KDE-Plasma-Widget "HeimTicker".

%prep
%setup -q -n heimticker-%{version}

%build
# nichts zu tun – vorgefertigter Flutter-Build

%install
install -d %{buildroot}/opt/heimticker
cp -a bundle/. %{buildroot}/opt/heimticker/
mv %{buildroot}/opt/heimticker/tvlight %{buildroot}/opt/heimticker/heimticker
install -d %{buildroot}%{_bindir}
ln -s /opt/heimticker/heimticker %{buildroot}%{_bindir}/heimticker
install -Dm644 de.tvlight.tvlight.desktop %{buildroot}%{_datadir}/applications/de.tvlight.tvlight.desktop
install -Dm644 de.tvlight.tvlight.metainfo.xml %{buildroot}%{_datadir}/metainfo/de.tvlight.tvlight.metainfo.xml
for s in 48 64 128 256 512; do
  install -Dm644 icons/hometicker_$s.png %{buildroot}%{_datadir}/icons/hicolor/${s}x${s}/apps/heimticker.png
done
install -d %{buildroot}%{_datadir}/plasma/plasmoids/de.tvlight.widget
cp -a plasmoid/de.tvlight.widget/. %{buildroot}%{_datadir}/plasma/plasmoids/de.tvlight.widget/

%files
%license LICENSE LICENSE-OFL.txt
%doc THIRD_PARTY_LICENSES.md
/opt/heimticker
%{_bindir}/heimticker
%{_datadir}/applications/de.tvlight.tvlight.desktop
%{_datadir}/metainfo/de.tvlight.tvlight.metainfo.xml
%{_datadir}/icons/hicolor/*/apps/heimticker.png
%{_datadir}/plasma/plasmoids/de.tvlight.widget

%changelog
* Sun Dec 20 2026 HeimTicker <heimticker@localhost> - 0.13.0-1
- Geschäftszahlen in sechs Abschnitten mit Frage (Wachstum, Vom Umsatz zum Gewinn, Cash, Je Aktie, Bilanz,
  Bewertung), einklappbar und umsortierbar; Farben nach Bedeutung
- Fluss vom Umsatz zum Gewinn (Sankey) und Wasserfall, Jahr/Quartal/TTM, Vorjahresvergleich
- Margen, Kostenquoten, Wachstum, Cashflow-Wasserfall, Cash-Conversion, ROE/ROA, Verwässerung/Rückkauf,
  Ausschüttungsquote, Bilanzstruktur, Nettoverschuldung, Piotroski F-Score, Altman Z-Score
- Neue Berichtsposten aus SEC (US-GAAP) und ESEF (IFRS)
* Tue Dec 15 2026 HeimTicker <heimticker@localhost> - 0.12.0-1
- Firmen-Chart: Zukunftsbereich (3M bis 2J oder bis Ende der letzten Marke), feste oder automatische Skala
- Marken direkt im Chart einfügen und an Ecken/Endpunkten über Preis und Zeitraum ziehen
- Neue Reiter Bestand (Ø Einstand inkl. Gebühren, Gewinnschwelle, Buchungen) und Simulation
  (Nachkauf in einer Zone, kompletter Verkauf in einer zweiten, Szenarien je Firma)
* Sun Dec 13 2026 HeimTicker <heimticker@localhost> - 0.11.0-1
- Datenquellen austauschbar: Quelle je Datenart (Kurse/Historie, Suche, Wechselkurse, Edelmetall)
- Yahoo Finance nur noch als persönliche Konfiguration mit Hinweis auf die Nutzungsbedingungen, Schlüsselfeld vorbereitet
- Weitere Anbieter mit eigenem Schlüssel: EODHD, Alpha Vantage, Twelve Data; Wechselkurse weiter EZB (Frankfurter)
- API-Schlüssel im Schlüsselspeicher (libsecret), nie in Sicherung, Protokoll oder Fehlermeldung
- Keine voreingerichteten Händler mehr; Händlerprofile zum Importieren, bisherige Seiten werden übernommen
- Abrufbremse und Pause nach HTTP 429; Quelle und Stand je Kurs sichtbar
* Wed Dec 09 2026 HeimTicker <heimticker@localhost> - 0.10.0-1
- Firmenbewertung: Reiter Analysen › Firmen; Schalter je Aktie, je Liste und für Favoriten
- Firmenseite: Übersicht (Kennzahlen mit Quelle, Profil aus Wikipedia), Chart, Kennzahlen, Berichte, Nachrichten, Bewertung
- Geschäftszahlen je Geschäftsjahr und Quartal (SEC), EU-Firmen über ESEF (GLEIF, filings.xbrl.org)
- Chartebenen: Fibonacci automatisch, Allzeithoch, eigene Linien/Zonen/Beschriftungen, 4-Stunden-Kerzen
- Eigene Werte, KGV-Schätzungen, Berichte als Link oder PDF

* Tue Dec 08 2026 HeimTicker <heimticker@localhost> - 0.9.1-1
- Edelmetall: neuere Händlerpreise anderer Größen im Bestand übertragen ihre Entwicklung (gepunktete Linie)
- Händlerpreise abrufen: Tabelle enthält alle Größen im Bestand, dazu Gold 1 oz, 50 g, 100 g und Silber 500 g
- Grafik: Hinweis auf letzten Stichtag der Gewichtsklasse; Legende Händlerpreis als Dreieck

* Sun Dec 06 2026 HeimTicker <heimticker@localhost> - 0.9.0-1
- Portfolio: Investiert (Durchschnittskosten), Verkaufswert und Wiederbeschaffungswert mit Gewinn/Verlust
- Bestand: Zusammenfassung, Entwicklung und Aufteilung oben zuschaltbar; Handy-Zeilen und Metallkarte neu aufgeteilt
- Entwicklung: Käufe und Verkäufe als Balken in der Linie; Wiederbeschaffung und Investiert zuschaltbar; realisierte Gewinne
- Widget-Editor in drei Schritten (Inhalt, Darstellung, Format); neue Kacheln: Benchmark, Online-Abfrage, Edelmetall, Fundamentaldaten, Berichte, Wissen
- Diagnose-Seite, Verkaufsgebühr, Sicherung mit Kennwort, Android-Sicherung abgeschaltet, Downloads beim Laden begrenzt
- Vergleich: jüngere Werte verkürzen den Zeitraum nicht mehr, beginnen später und sind als unvollständig gekennzeichnet
- Bau prüft vorher mit flutter analyze und flutter test; appimagetool mit fester Version und Prüfsumme

* Fri Dec 04 2026 HeimTicker <heimticker@localhost> - 0.8.1-1
- Händlerimport: höherer Preis ist immer „Händler verkauft“; zweiter Preis aus dem Seitentext, Verkaufs- und Ankaufseite zusammengeführt
- Metallkurse mit Ersatzquelle (Spotkurs), Stand und Quelle sichtbar, Kurse alle 30 Minuten automatisch

* Thu Dec 03 2026 HeimTicker <heimticker@localhost> - 0.8.0-1
- Kacheln und Widgets in zwölf Größen 2x1 bis 4x4 mit Mindestgröße je Typ
- Titel ein/aus, Titel- und Schriftgröße, kompakte Kopfzeile
- Dashboard als Raster mit Bearbeiten-Modus: Kacheln ziehen, verschieben, Größe ändern

* Wed Dec 02 2026 HeimTicker <heimticker@localhost> - 0.7.3-1
- Charts: alle Käufe im sichtbaren Zeitraum (blau), Verkäufe grün bei Gewinn und rot bei Verlust

* Wed Dec 02 2026 HeimTicker <heimticker@localhost> - 0.7.2-1
- Charts der Positionen und Analysen: Käufe als dünne senkrechte blaue Linie mit Punkt beim Kaufpreis
- Designs aus Heimora: Abendglut (dunkles Orange, Golden Gate bei Sonnenuntergang), Schiefer, Gletscher, Lavendel
- file_picker 13: Dateidialoge unter Linux über das Desktop-Portal

* Wed Dec 02 2026 HeimTicker <heimticker@localhost> - 0.7.1-1
- Sicherheit: nur http/https-Links, Schutz vor Formeln in CSV-Exporten, Datenordner nur für den eigenen Benutzer,
  robuste HTML-Entitäten, Online-Chart ohne Skript-Einschleusung, KDE-Widget ohne Shell-Einschleusung
- Lizenz GPL-3.0-or-later; Lizenztexte und Liste der Fremdkomponenten im Paket

* Fri Nov 20 2026 HeimTicker <heimticker@localhost> - 0.7.0-1
- Edelmetall: Bewertung je Kauf mit eigenem Gewicht (behebt zu hohe Summen bei gemischten Größen, alle Metalle)
- Fenster Buchungen (Tabelle), Bewertung je Kauf, Bestand › Bewertungsdetails
- Händlerpreise: Verkaufs- und Ankaufseite, Seiten im Dialog ergänzen, Übernahme als Stichtagspreise

* Fri Nov 20 2026 HeimTicker <heimticker@localhost> - 0.6.2-1
- Händlerpreise: fehlender Ankauf aus Aufschlag (Gold 16 %, Silber 27 %), Ankaufseiten, CSV-Import im Dialog
- Gewicht in Bestandsliste (Summe) und Beschaffungsbericht

* Fri Nov 20 2026 HeimTicker <heimticker@localhost> - 0.6.1-1
- Edelmetall-Positionen nach Kurs auf Gewicht umstellbar (Vorschau alt/neu)
- Kupfer (HG=F je Pfund), Gewicht in Bestand, Entwicklung und Berichten, Ø je Gramm
- Händlerpreis-Import meldet die Wirkung je Position und ersetzt doppelte Zeilen

* Fri Nov 20 2026 HeimTicker <heimticker@localhost> - 0.6.0-1
- Neuer Name HeimTicker (ersetzt das Paket hometicker; Daten bleiben)
- Edelmetall: Stichtage aus Käufen, Händlerpreise je Größe mit Abruf von Händlerseiten,
  Bewertung zu „Händler kauft“, 3-Linien-Grafik, Plausibilitätsprüfung
- Seiten unten nicht mehr abgeschnitten; Dichte „Kompakt“

* Fri Nov 20 2026 HeimTicker <heimticker@localhost> - 0.5.1-1
- Reiter Listen und Berichte (Beschaffung, Entwicklung, Bestand, Verkäufe als PDF/CSV)
- Designs Klassik, Nachtblau, Dunkelwald, Hoher Kontrast; Hintergrundbild der Übersicht
- Widget-Editor mit Vorschau (Inhalt, Darstellung, Größe, Anordnung, Farben)
- Vergleich Start=100/Prozent/Log/Preis/Einzeln; Geschäftszahlen US-Firmen (SEC)
- Linux: zusätzlich DEB und AppImage, Autostart des Mini-Fensters, AppStream-Daten
* Fri Nov 20 2026 HeimTicker <heimticker@localhost> - 0.4.2-1
- Umbenennung in HeimTicker, neues Logo und App-Symbol auf allen Plattformen
* Fri Nov 20 2026 HeimTicker <heimticker@localhost> - 0.4.1-1
- Listen per CSV importieren/exportieren; Einstellungen, Listen und Widgets als JSON

* Thu Nov 19 2026 HeimTicker <heimticker@localhost> - 0.4.0-1
- Vergleichsgruppen (z. B. KI-Aktien) gegen Vergleichsindex, Kachel Vergleich
- Anzeigegröße in Prozent einstellbar

* Thu Nov 19 2026 HeimTicker <heimticker@localhost> - 0.3.2-1
- Android: Startfehler ClassNotFoundException (path_provider_android 2.3) behoben

* Thu Nov 19 2026 HeimTicker <heimticker@localhost> - 0.3.1-1
- Start mit Ladeanzeige, Fehlermeldung und startup.log statt schwarzem Bildschirm

* Wed Nov 18 2026 HeimTicker <heimticker@localhost> - 0.3.0-1
- Reiter Nachrichten (Yahoo, EQS, Google News, optional Finnhub/Alpha Vantage) und Analysen
- Kacheln Nachrichten und Analyse, Online-Chart optional

* Wed Nov 18 2026 HeimTicker <heimticker@localhost> - 0.2.1-1
- CSV-Import erkennt Stichtagspreis- und Händlerkurs-Format an der Kopfzeile

* Wed Nov 18 2026 HeimTicker <heimticker@localhost> - 0.2.0-1
- Yahoo-Abruf für GC=F/SI=F repariert, Händlerkurse Gold/Silber, Positionsergebnis, Dashboards, Chart-Widgets
* Sun Nov 15 2026 HeimTicker <heimticker@localhost> - 0.1.0-1
- Erste Version: Portfolio-Kern, Edelmetall-Bewertung, Messpunkte, CSV-Import/-Export, Widgets
