# PrioCar für Android

PrioCar zeigt auf der Karte die nächste eindeutig zuordenbare Hamburger Ampel. Wenn sich die letzten Schaltungen regelmäßig wiederholt haben, schätzt die App ein Grünfenster und den passenden Bereich für die Durchschnittsgeschwindigkeit. Ohne Ziel funktioniert die **freie Fahrt**. Wer eine Route wählt, erhält zusätzlich Abbiegehinweise.

<img src="docs/screens/hamburg.png" width="31%" alt="Temposchätzung und Route an der Willy-Brandt-Straße"> <img src="docs/screens/amsinck.png" width="31%" alt="Kamera in 97 Metern an der Amsinckstraße"> <img src="docs/screens/berlin.png" width="31%" alt="Karte außerhalb der Ampelabdeckung in Berlin">

Die Aufnahmen stammen aus einem Android-16-Emulator. Die Positionen sind simuliert. Die Hamburger Ampelmeldungen wurden live abgerufen. Die Kameras stammen aus dem mitgelieferten Datenbestand. [Ansicht im Querformat](docs/screens/wide.png) · [Übergabe aus Google Maps](docs/screens/maps.png) · [Route mit Kamerahinweis](docs/screens/route.png)

## Ausprobieren

1. **Hamburg ausprobieren** öffnet die Willy-Brandt-Straße mit simulierter Position und 30 km/h. Im Stand kann man damit beobachten, wie sich die Anzeige mit den echten Ampelmeldungen ändert. Eine Schätzung erscheint nur bei ausreichenden Daten.
2. **Standort verwenden** mit genauer Position erlaubt die freie Fahrt. Die App braucht Bewegung für die Fahrtrichtung. Ohne Fahrtanzeige ist GPS nur bei geöffneter App aktiv. Während der Fahrtanzeige läuft GPS auch bei gesperrtem Handy weiter.
3. Über den Regler oben rechts unter **Fahrt & Daten** die eigene Obergrenze für die Schätzung wählen. Voreingestellt sind 30 km/h. Die App erkennt keine Tempolimits.
4. Für eine Route ein Ziel suchen oder auf die Karte lange drücken. In [Google Maps einen Ort teilen](https://support.google.com/maps/answer/7101463?hl=de&co=GENIE.Platform%3DAndroid) und **PrioCar** auswählen, um ein vorhandenes Ziel zu übernehmen. Den markierten Ort prüfen und **Route starten** antippen. Bei einem Ortsnamen die Suche mit dem übernommenen Text bestätigen. Ein undurchsichtiger Ortscode allein reicht nicht aus.
5. Die blaue Linie und der Abbiegehinweis folgen der Route. Nach einer Abweichung kann man sie neu berechnen. Mit **×** endet die Route. Ein in Google Maps geöffnetes Ziel ist für PrioCar erst nach dem Teilen sichtbar. Die berechnete Route kann von Google Maps abweichen.

**Verkehr und Ampeln vor Ort haben Vorrang.** Die Daten können verspätet sein oder ausfallen. Nie beschleunigen, um eine Ampel noch zu erreichen. Die App kennt weder Warteschlangen noch kurzfristige Eingriffe in die Steuerung. [§ 3 StVO](https://www.gesetze-im-internet.de/stvo_2013/__3.html) und [§ 37 StVO](https://www.gesetze-im-internet.de/stvo_2013/__37.html) beachten.

## Android Auto

Über **Fahrt & Daten → Android Auto** die Vorschau ansehen und die Fahrtanzeige starten. Der linke Bereich zählt bis zum nächsten geschätzten Farbwechsel auf Grün oder Rot. Rechts steht bei Rot die rechnerische Höchstgeschwindigkeit, bei Grün die Mindestgeschwindigkeit bis zum Beginn von Gelb. Der untere Bereich erscheint nur bei aktivierter Kameraquelle mit einer passenden Meldung.

<img src="docs/screens/widget-red.png" width="49%" alt="Rote Ampel mit Zeit bis Grün, Höchsttempo und Kamerahinweis"> <img src="docs/screens/widget-green.png" width="49%" alt="Grüne Ampel mit Zeit bis Rot und Mindesttempo">

Die Bilder zeigen Testwerte im Widget-Format. Die App prüft die Anzeige alle 500 ms. Neue Messungen, verfügbare Widgets und die Aktualisierung auf dem Fahrzeugdisplay hängen von den Datenquellen und dem Host ab. [Einrichtung, Einschränkungen und Medienkarte](docs/android-auto.md)

## Abdeckung

Unter **Fahrt & Daten → Abdeckung prüfen** lassen sich Stadt, Straße oder Kreuzungsnummer suchen. Die Suche läuft lokal. Tippe auf die Kreuzung und dann auf **Abrufen**, um für eine Signalgruppe die letzte gemeldete Farbe mit Uhrzeit zu sehen. Das geht auch ohne GPS. Die Momentaufnahme wird nur auf erneuten Abruf aktualisiert.

Der Hamburger Datenstrom umfasst in PrioCar **6.370 Kfz-Fahrbeziehungen an 522 Kreuzungen** mit kürzlich beobachteten Signalen beim Katalogabruf am 21.12.2026. Darin enthalten sind zwei Grenzkreuzungen bei Norderstedt und eine bei Schenefeld. [Welche anderen Städte liefern Daten?](docs/signals.md) Einzelne Meldungen können jederzeit fehlen. Außerhalb der Abdeckung bleiben Karte, Suche, Routenführung und die optionale Kameraanzeige verfügbar.

Bei einer passenden Zufahrt in bis zu 250 m Entfernung fragt PrioCar die letzten 24 Signalwechsel direkt bei Hamburg ab. Die App berücksichtigt Fahrtrichtung, Haltelinie und bei aktiver Route die Ausfahrt. Bei konkurrierenden Signalgruppen wird keine Richtung geraten. Der angezeigte Zustand ist die letzte Meldung der Stadt.

Für eine Schätzung müssen mindestens drei vollständige Schaltzyklen vorliegen. Umlauf und Grünzeit dürfen jeweils höchstens vier Sekunden schwanken. Die App nutzt die Überschneidung der beobachteten Zeitfenster und zieht zusätzlich vier Sekunden am Anfang und fünf am Ende ab. Die Anzeige einer Geschwindigkeit erfordert ausreichend genaue und frische GPS-Daten. Der vorgeschlagene Bereich ist nach oben durch die aktuelle Geschwindigkeit und die gewählte Obergrenze begrenzt. Das Grünfenster ist eine lokale Schätzung ohne amtliche Prognose oder Garantie.

## Kameras

**Standardmäßig aus.** In Deutschland dürfen Fahrzeugführende Blitzerwarnungen während der Fahrt nicht verwenden. Für die Planung im Stand einschalten und vor der Fahrt wieder ausschalten. [§ 23 Abs. 1c StVO](https://www.gesetze-im-internet.de/stvo_2013/__23.html)

Unter **Fahrt & Daten → Blitzer auf der Karte** eine Quelle auswählen. Bei eingeschalteter Anzeige geht das über **Datenquelle wechseln**. Im Stand ohne Route sieht man den nächsten Punkt im Umkreis. Auf der Route prüft die App den Abstand entlang der Strecke.

* **Nur Offline-Karte** enthält 78.079 feste Punkte aus mehreren Regionen. Die Daten können veraltet sein, fehlen oder für eine andere Fahrtrichtung gelten.
* **Blitzer.de direkt** ist nur in der persönlichen Android-Version mit dem separat bereitgestellten Datenmodul verfügbar. PrioCar aktualisiert selbstständig feste Standorte wöchentlich und mobile Meldungen alle fünf Minuten bei aktivem Standort in der App oder während der Fahrtanzeige. Weder Dash noch die Original-App müssen installiert sein. Ohne Netz bleiben gespeicherte feste Standorte verfügbar. Zehn Minuten nach dem letzten erfolgreichen Mobilabruf blendet PrioCar mobile Punkte aus. Im Direktmodus erscheinen ausschließlich Daten dieser Quelle. Auswahl, Abstand und Zeitpunkt der Anzeige berechnet PrioCar selbst.
* **Mit Blitzer.de Dash koppeln** ist optional. Nur für diese Quelle in Dash ab Build 138 unter **Einstellungen → Allgemein → Aktuellen Blitzer mit PrioCar teilen** einschalten. Dash muss laufen und selbst eine Kamera melden. Beide Apps müssen mit demselben Schlüssel signiert sein. Die einzelne aktuelle Dash-Meldung hat Vorrang vor den Offline-Punkten. Ihr Abstand ist die Luftlinie.

## Daten und Datenschutz

Es gibt keine Fahrtaufzeichnung, Anmeldung oder eigenen Server. Die App speichert Einstellungen und zwischengespeicherte Kartenkacheln auf dem Gerät. Suchergebnisse und Straßenabfragen bleiben im Arbeitsspeicher. Netzbetreiber und angefragte Dienste können die jeweiligen Anfragen sehen.

* **Hamburg** erhält die ID der angefragten Ampel. Quellen sind [Traffic Lights Data Hamburg](https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6) und [Lichtsignalanlagen Hamburg](https://suche.transparenz.hamburg.de/dataset/lichtsignalanlagen-hamburg46) der Freien und Hansestadt Hamburg, zuständige Behörde – Landesbetrieb Straßen, Brücken und Gewässer. [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0). Kfz-Fahrbeziehungen wurden gefiltert, vereinfacht und mit Kreuzungsnamen verknüpft. [Leitfaden zu den Messwerten](https://www.daten-hamburg.de/tlf_public/TLD_UsageGuide_V1.2.pdf)
* **Karte und Routing** verwenden [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright) unter ODbL. OpenStreetMap erhält Kachelanfragen für den sichtbaren Kartenausschnitt. [Photon von komoot](https://photon.komoot.io/) erhält bei manueller Suche den Suchtext und ggf. die Umgebung. [OSRM von FOSSGIS](https://routing.openstreetmap.de/about.html) erhält bei der Routenberechnung Start und Ziel. [Kartenfehler melden](https://www.openstreetmap.org/fixthemap). Google-Kurzlinks werden über Google aufgelöst.
* **Offline-Kameradaten** stammen aus [hvdwolf / SpeedAlert Databases](https://github.com/hvdwolf/SpeedAlert_Databases) unter [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) auf Basis von OpenStreetMap. Koordinaten wurden gerundet, zusammengeführt und von Duplikaten bereinigt. [Datenstände und Regionen](assets/drive/camera_sources.json). Straßennamen aus dem [Geofabrik-Auszug Hamburg](https://download.geofabrik.de/europe/germany/hamburg.html) sind separat unter ODbL verfügbar. Fehlende Straßennamen kann Android mit der Kameraposition online ermitteln.
* **Blitzer.de direkt** speichert seine Datenbanken auf dem Gerät. Erst nach Auswahl dieser Quelle gehen Position, Tempo, Fahrtrichtung, App-Version und eine Installationskennung an den Originaldienst. Im Beispielmodus sind Position und Bewegung simuliert. Die Freigabe lässt sich über den Schalter für die Kameraanzeige widerrufen.

Die öffentlichen Dienste eignen sich für gelegentliche persönliche Nutzung. Vor breiter Verteilung eigene Kapazitäten einplanen und die [Kachelrichtlinie](https://operations.osmfoundation.org/policies/tiles/), Such- und Routingbedingungen prüfen.

## Entwicklung

PrioCar setzt den [PrioBike-Fork](https://github.com/priobike/priobike-flutter-app) als eigenständige Android-App mit der Paketkennung `de.nabil.priocar` fort. Die früheren Radverkehrsdienste, das alte Oberflächendesign und die Deployment-Workflows sind in [legacy](legacy/) archiviert. Der ursprüngliche vollständige Stand ist im Commit `d8c1f0c6` verfügbar. Der aktive Build benötigt weder Mapbox-Token noch Firebase-Konfiguration. Der Dart-Paketname bleibt `priobike`.

Getestet mit Flutter 3.35.7, Dart 3.9.2, JDK 17 und Android SDK 36. Mindestversion Android 8 (API 26).

```sh
flutter pub get
flutter analyze
flutter test
dart run tools/live_probe.dart 2421
flutter run
```

Für eine signierte APK die eigene lokale `android/key.properties` nach dem Beispiel anlegen und `flutter build apk --release` ausführen. Schlüssel und Zugangsdaten gehören nicht ins Repository. Der optionale Dash-Zugriff setzt dieselbe Signatur voraus. Der öffentliche Build enthält die Offline-Karte und die optionale Dash-Schnittstelle. Das private Datenmodul und seine Datenbanken sind hier nicht enthalten. Die Integration lässt sich mit `flutter test --dart-define=PRIOCAR_ORIGINAL=true` anhand simulierter Antworten prüfen.

Die Kataloge sind im Repository enthalten. Zum Aktualisieren dienen `python3 tools/hamburg_catalog.py`, `python3 tools/cameras.py` mit curl und 7z sowie [tools/camera_streets.py](tools/camera_streets.py) mit einem passenden Hamburg-Auszug. Anschließend die Datenänderungen und Referenztests prüfen. Der [Prüfbericht](docs/checks.md) beschreibt die Grenzen der Tests. Der Quellcode steht unter der [MIT-Lizenz](LICENSE). Die gesonderten Datenlizenzen bleiben bestehen.
