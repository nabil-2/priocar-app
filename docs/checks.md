# Prüfstand vom 22. Dezember 2026

## Version 2.7.0

* Alle 224 Flutter-Tests bestanden in beiden Konfigurationen von `PRIOCAR_ORIGINAL`. `flutter analyze --no-pub` meldete keine Probleme. Android Lint meldete 0 Fehler und 35 Warnungen.
* Die [Bibliothek](../test/places_test.dart) wurde mit Speichern, Umbenennen, Zuordnung von Zuhause und Arbeit, zeitlicher Gewichtung, Begrenzung auf 100 verschiedene Ziele, pausiertem Verlauf, parallelen Änderungen und Speicherfehlern geprüft. Die [Suchtests](../test/place_search_test.dart) decken die Filterung ohne Netzabfrage, Koordinaten, die Darstellung bei großer Schrift und die Verwaltung des Verlaufs ab.
* Die [Tests der Zielvorschau](../test/phone_bookmarks_test.dart) und [Google-Navigation](../test/google_guidance_test.dart) verwenden simulierte Antworten für App-Wechsel und Navigation. Sie prüfen unter anderem, dass der Wechsel zum Standardanbieter dieselbe Fahrt nur einmal zählt und der persönliche Name nicht als Wegpunkttitel ans SDK geht.
* Alle drei Tests im [AndroidX-Testhost](../android/app/src/androidTest/java/de/nabil/priocar/CarHostTest.java) bestanden. Die neue Zielauswahl prüft lokale Vorschläge vor der Online-Suche, verspätete Ergebnisse und die Auswahl per Koordinaten. Ein Test startete mit simulierten Positionen eine echte OSRM-Route in Hamburg. Das Ziel erschien anschließend auf dem Handy und blieb mit einem neu vergebenen Namen nach einem Neustart der App erhalten.
* Die signierte APK aktualisierte Version 2.6.2 auf dem Android-16-Emulator. Nach einer Umbenennung, dem Pausieren und Löschen des Verlaufs sowie einem Neustart blieben der eigene Name, die gespeicherten Orte und die Zuordnungen zu Zuhause und Arbeit erhalten. Der Verlauf war leer und weiterhin pausiert. Das Standardpaket bestand die Validierung mit bundletool. Signaturen und Prüfsummen beider Pakete wurden geprüft.
* Die Aufnahmen in der [Anleitung](../README.md#ziele-speichern-und-wiederfinden) verwenden eine vorbereitete Liste mit Hamburger Beispielorten und simulierten Fahrthäufigkeiten auf Android 16. Die installierbare APK enthält keine Beispielziele. Der Test umfasst keine echte Fahrzeugprojektion und keine Google-Navigation mit freigeschaltetem Schlüssel.

## Version 2.6.2

* Die [Handy-Anzeige](android-auto.md#auf-dem-handy-ohne-android-auto) wurde ohne verbundenes Fahrzeug geprüft. Auf Android 16 ließ sich bei verweigerten Benachrichtigungen direkt die passende Android-Einstellung aufrufen. Nach der Freigabe erschien die laufende Fahrt. Bei simulierten Positionen entlang der Willy-Brandt-Straße in Hamburg aktualisierte sich der Player im Hintergrund mit live abgerufenen Ampeldaten. Die Werte verschwanden nach dem Ausbleiben aktueller Positionen.
* Der [Test der Benachrichtigung](../tools/auto_test/) lief mit der signierten APK auf Android 13 und Android 16. Simulierte Daten prüften den Wechsel von Rot zu Grün, das Entfernen eines Kamerahinweises, den Wechsel in den Medienplayer und zurück sowie den Ablauf der Daten. **Beenden** entfernte die Benachrichtigung. Der Test prüfte zusätzlich die sichtbaren Texte der Android-Oberfläche bei im Hintergrund laufender App. In einem ersten Build verschwand nach **Pause** die Benachrichtigung auf Android 13, obwohl der Systemdienst sie noch führte. Getrennte IDs für Fahrtanzeige und Player behoben das Problem.
* Die APK aktualisierte Version 2.6.1 auf Android 16. Signatur, Ausrichtung, [Keystore](../tools/key_test/) mit Testschlüsseln und [Medienbrowser](../tools/auto_test/) einschließlich des Zugriffs auf veraltete Vorschaubilder wurden geprüft. Das separate Standardpaket bestand die Validierung mit bundletool.
* Alle 194 Flutter-Tests bestanden in beiden Konfigurationen von `PRIOCAR_ORIGINAL`. `flutter analyze --no-pub` lief ohne Befund. Android Lint meldete 0 Fehler und 35 Warnungen. Neu ist die Empfehlung, bei der Erzeugung des Player-Hintergrunds die Kotlin-Erweiterung für Bitmaps zu verwenden.
* Die Tests liefen auf Emulatoren. Die Anordnung der Steuerelemente auf anderen Geräten, die Anzeige im Fahrzeug und die reale Audioausgabe sind ungeprüft.

## Version 2.6.1

* Alle 193 Flutter-Tests bestanden im Standardbuild und mit `PRIOCAR_ORIGINAL=true`. `flutter analyze --no-pub` lief ohne Befund. Android Lint meldete für den Release-Build 0 Fehler und 34 Warnungen. Dazu gehören Hinweise auf neuere Build-Werkzeuge, Kotlin-Erweiterungen und die Lebensdauer von Diensten.
* Die neuen [Tests der Suche](../test/phone_search_test.dart) und [Handy-Abläufe](../test/phone_flow_test.dart) prüfen verspätete Antworten, das Verwerfen einer laufenden Anfrage, die Vorschau von geteilten Zielen und Kartenfehler bei großer Schrift im Querformat. Auf Android 16 führte eine ungefähre Standortfreigabe zur Einstellungsoption. Nach Freigabe des genauen Standorts ließ sich die Route zum geteilten Ziel Hamburg Hauptbahnhof mit simuliertem GPS starten.
* Alle drei Tests im [AndroidX-Testhost](../android/app/src/androidTest/java/de/nabil/priocar/CarHostTest.java) bestanden. Sie prüfen unter anderem die Route bei GPS-Ausfall, das Abbrechen einer Neuberechnung, verspätete Antworten nach Navigationsende und Abzweigungen ohne Richtungsangabe. Der Test mit simulierten Positionen nutzte eine echte Route in Hamburg.
* Der [Live-Abruf](../tools/live_probe.dart) für Datenstrom 2421 lieferte am 22. Dezember um 06:57 UTC 24 Beobachtungen. Die [Wiedergabe](forecast.md) der 41.023 gespeicherten Beobachtungen aus 29 Datenströmen ergab bei Eingang der Phasenmeldungen 14.530 Zeitschätzungen für 19.425 auswertbare Wechsel. Der mittlere absolute Fehler lag bei 1,68 s. Bei unsicheren Schätzungen von Grün auf Gelb waren es 6,15 s. Diese Stichprobe war bereits bei der Entwicklung bekannt.
* Das Standard-App-Bundle bestand die Validierung mit bundletool. Aus dem Bundle erzeugte, lokal signierte Teilpakete ließen sich auf Android 16 installieren und starten. Beide Android-Auto-Dienste wurden erkannt. Der Test der Kartenfläche in 800 × 480 und 1280 × 720 bestand.
* Die privat signierte APK aktualisierte Version 2.6.0 auf Android 16. Signatur, Ausrichtung, [Keystore](../tools/key_test/) mit künstlichen Schlüsseln, [Medienkarte](../tools/auto_test/) einschließlich Ablauf und Sperrung alter Vorschaubilder und [Kartenfläche](../tools/projection_test/) wurden geprüft.
* Getestet wurden der AndroidX-Testhost und Android-Emulatoren. Die reale Fahrzeugprojektion, das Kombiinstrument, die akustische Ausgabe und die Google-Navigation mit einem freigeschalteten Schlüssel sind weiterhin ungeprüft. Es gab keine Veröffentlichung über Google Play.

## Version 2.6.0

* Alle 163 Flutter-Tests bestanden in beiden Konfigurationen von `PRIOCAR_ORIGINAL`. Die statische Analyse lief ohne Befund. Die Tests prüfen unter anderem das Trennen der Projektion, die unabhängige Medienkarte und den Ablauf von GPS- und Ampelinformationen.
* Im [AndroidX-Testhost](../android/app/src/androidTest/java/de/nabil/priocar/CarHostTest.java) auf Android 16 bestanden zwei Tests. Der erste prüfte den Start ohne geöffnete Telefonansicht, die Zielübergabe über einen Navigations-Intent, Abbiegehinweise, das Verlassen der Route, den Stopp durch den Host und den erneuten Verbindungsaufbau. Der zweite nutzte simulierte GPS-Positionen in Hamburg. Der Host erhielt eine echte OSRM-Route zum Hauptbahnhof mit Abbiegehinweis und geschätzter Restzeit. Die Route blieb beim Öffnen und Schließen der Handy-App verfügbar.
* Die signierte APK aktualisierte Version 2.5.0. Der [Oberflächentest](../tools/projection_test/) prüfte die beiden Dienste, die Berechtigungen und die Fahrzeugbeschreibung. Er erzeugte die [Kartenaufnahmen](android-auto.md) in 800 × 480 und 1280 × 720, prüfte das Leeren der Darstellung und die Freigabe der virtuellen Displays. Der Test der Medienkarte und der Keystore-Test mit künstlichen Schlüsseln bestanden ebenfalls.
* Das separate Standard-App-Bundle bestand die Validierung mit bundletool. Die daraus für den Emulator erzeugten und lokal signierten Teilpakete ließen sich installieren und starten. Android fand den Navigationsdienst und den Medienbrowser. Beide Auflösungen bestanden auch mit diesen Teilpaketen den Oberflächentest.
* Die Emulatoren enthalten lediglich einen Platzhalter für die Android-Auto-App. Der tatsächliche Launcher, die Host-Oberfläche, die Projektion ins Fahrzeug, das Kombiinstrument und die Audioausgabe sind ungeprüft. Es gab keine Veröffentlichung über Google Play.

## Version 2.5.0

* Die statische Analyse lief ohne Befund. Alle 156 Flutter-Tests bestanden in beiden Konfigurationen von `PRIOCAR_ORIGINAL`. Die Tests der [Google-Navigation](navigation.md) verwendeten simulierte SDK-Antworten. Sie prüften unter anderem, dass eine Aktualisierung der Anzeige keine neue Route anfordert, eine Neuberechnung den alten Verlauf verwirft und bei Fehlern eine Auswahl angeboten wird.
* Auf dem Android-16-Emulator ließ sich die signierte APK über Version 2.4.0 installieren. Der [Keystore-Test](../tools/key_test/) prüfte mit künstlichen Schlüsseln das Speichern, Lesen, Ersetzen und Löschen. Das Eingabefeld war verdeckt. Android sperrte Bildschirmaufnahmen auf der Einrichtungsseite und gab sie beim Verlassen wieder frei.
* Ohne Schlüssel zeigte die App an der simulierten Position in Hamburg die Live-Ampel an. Ein geteilter Google-Maps-Link übernahm den Hauptbahnhof als Ziel. Die Beispielroute mit OSRM zeigte den Abbiegehinweis, den weiteren Verlauf und die Ampelschätzung. Der [Android-Test der Medienkarte](../tools/auto_test/) bestand einschließlich Ablauf und Sperrung alter Bilder.
* Es lag kein berechtigter Google-Schlüssel vor. Der Abruf der Google-Karte, echte Google-Routen, Sprachführung und automatische Neuberechnung im Straßenverkehr blieben ungeprüft. Ein Test im Fahrzeug steht aus.

## Version 2.4.0

* Alle 143 Flutter-Tests bestanden in beiden Konfigurationen von `PRIOCAR_ORIGINAL`. Die statische Analyse lief ohne Befund. Zum [Vergleich der Prognosen](forecast.md) wurden die Messungen von 29 Hamburger Signalgruppen nachgespielt.
* Die signierte APK lief auf dem Android-16-Emulator. Im Hamburg-Beispiel zeigte sie bei echten Grünmeldungen einen goldenen Geschwindigkeitsbereich und bei Rot den Durchschnitt einschließlich Halt. Beim Trennen der Netzwerkverbindung verschwand die Ampelfarbe. Die Anzeige wechselte auf ein graues Vergleichstempo. Nach Wiederherstellung der Verbindung erschienen wieder aktuelle Daten. Auch auf der Beispielroute zum Hauptbahnhof blieb die Anzeige sichtbar.
* Der [Android-Test](../tools/auto_test/) prüfte die Medienkarte einschließlich goldener Näherungszeichen und der Angabe „ca.“ im Titel. Die Prüfung auf Ablauf der Werte und Sperrung alter Bilder bestand.
* Beim Start des Emulators reagierten die Systemoberfläche und Google-Dienste zeitweise nicht. In einer Aufnahme beim Farbwechsel aktualisierte sich das Kartensymbol etwas später als die Textzeile. Die Testfahrt nutzte eine simulierte Position. Fahrzeugsystem und Straßenverkehr wurden nicht getestet.

## Version 2.3.0

* `flutter analyze --no-pub` lief ohne Befund. Alle 123 Tests bestanden in beiden Konfigurationen von `PRIOCAR_ORIGINAL`. Neue Tests decken unter anderem den Wechsel über Nord, Richtungswechsel, Halt, GPS-Sprünge, manuelles Verschieben, den offenen Zielpunkt, die Reststrecke und die Übergabe an Google Maps ab.
* Auf dem Android-16-Emulator wurde mit simulierter Position eine Route zum Hamburger Hauptbahnhof berechnet. Geprüft wurden [Fahransicht, Nordansicht und Querformat](navigation.md) sowie die Ampelanzeige mit echten Messungen. Bei einer weiteren Route zur Holzbrücke sank die Restentfernung bis zur Abbiegung mit den simulierten Positionswechseln von 98 auf 65 m. Wischen verschob nach einer Korrektur die Karte, langes Drücken wählte einen Kartenpunkt. Das Fadenkreuz nahm die Verfolgung wieder auf.
* Die im Emulator installierte Google-Maps-App öffnete nach der Zielübergabe ihre Begrüßung für die Navigation. Eine Fahrt in der Google-App wurde nicht getestet. Der alternative Build für das eingebettete Maps SDK kompilierte mit einem Platzhalter. Für den Abruf von Google-Kartendaten fehlte ein freigeschalteter Schlüssel.
* Der private Build aktualisierte im Emulatortest sowohl feste als auch mobile Kameras. Die [Android-Auto-Prüfung](../tools/auto_test/) der signierten APK bestand. Eine Prüfung im realen Fahrzeug steht aus. Die Bildrate der Softwaregrafik im Emulator lässt keine Aussage über die Leistung auf einem Handy zu.

## Version 2.2.0

* `flutter analyze --no-pub` lief ohne Befund. Alle 95 Tests bestanden in beiden Konfigurationen von `PRIOCAR_ORIGINAL`. Dazu gehören die Zeit bis Rot und Grün, die Tempogrenzen, fehlende Richtung, veraltete Daten und der Start und Stopp der Fahrtanzeige.
* Der [Android-Test](../tools/auto_test/) öffnete den Medienbrowser auf einem Android-16-Emulator. Er prüfte Play und Pause sowie drei synthetische Szenarien in zwei Bildformaten. Nach 3,25 Sekunden ohne Aktualisierung war die Anzeige wie vorgesehen leer und der Zugriff auf die alten Bilder gesperrt.
* Bei simulierter Position mit echten Hamburger Messungen aus [Datenstrom 7282](https://tld.iot.hamburg.de/v1.1/Datastreams%287282%29/Observations) zeigten Widget und Mediensitzung bei Rot 17 Sekunden bis Grün und höchstens 24 km/h an. Bei Grün wurde unter anderem eine Restzeit von 23 Sekunden bis Rot und ein Mindesttempo von 23 km/h angezeigt. Die Werte sind Momentaufnahmen. Die Genauigkeit im Verkehr wurde nicht gemessen.
* Das Widget lief auf dem Startbildschirm weiter, während die App im Hintergrund war. **Beenden** in der Benachrichtigung stoppte die Fahrtanzeige und löschte die Werte. Die [Vorschau](android-auto.md) zeigt die von PrioCar erzeugten Bilder. Darstellung und Aktualisierungsrate auf einem echten Android-Auto-Display sind noch ungeprüft.

## Version 2.1.0

* `flutter analyze --no-pub` lief ohne Befund. Alle 78 Tests bestanden sowohl im Standardbuild als auch mit `--dart-define=PRIOCAR_ORIGINAL=true`. Der Direktmodus wurde mit simulierten Android-Antworten auf veraltete, leere und fehlerhafte Ergebnisse geprüft. Beim Start und nach Fehlern bleiben die Offline-Punkte im Direktmodus ausgeblendet.
* Der Test der Abdeckung prüft für Norderstedt die Knoten 2256 und 1738 sowie für Schenefeld den Knoten 783 mit der echten Fahrspurgeometrie. Die Suche prüft unter anderem Schreibvarianten von Straßennamen, manuelle Einzelabfragen und das Ausblenden veralteter Messwerte. [Datenquellen und Grenzen](signals.md)
* Für das separat gebaute Android-Modul lief nur PrioCar als nachinstallierte App auf einem Android-16-Emulator. Getestet wurden die Kameraanzeige mit simuliertem Hamburger Standort, Start ohne Netz, die automatische Aktualisierung nach Rückkehr der Verbindung und ein zweiter Mobilabruf nach etwa fünf Minuten. Die Datensätze dieser Quelle sind nicht Bestandteil des öffentlichen Projekts. Der Test vergleicht keine Warnzeitpunkte mit einem echten Fahrzeug.

## Version 2.0.0 und frühere Bildschirmaufnahmen

Getestet mit Flutter 3.35.7, JDK 17 und einem Android-16-Emulator. Die Aufnahmen in der README stammen aus dem Testlauf mit simulierten Positionen. Es gab keine Fahrt im Straßenverkehr.

* `flutter analyze` meldete keine Probleme.
* `flutter test` bestand 57 Tests. Sie prüfen unter anderem Signalwechsel, Zeitstempel, Datenverlust, widersprüchliche Fahrtrichtungen, Geschwindigkeitsgrenzen, Abzweigungen, Ortslinks, Kameranähe und den Abbruch der Freigabe.
* Die Geschwindigkeitsprüfung variiert Entfernung, Ortungsfehler, Geschwindigkeit und Zeitfenster. Sie prüft beide Enden des zurückgegebenen Bereichs bei konstanter Geschwindigkeit. Reales Bremsverhalten ist kein Teil dieser Rechnung.
* Die Kameradaten ließen sich aus den lokal zwischengespeicherten und per SHA-256 geprüften Quellarchiven bytegleich erzeugen.

## Hamburg und Navigation

Der Live-Test verwendete den [Datenstrom 2421](https://tld.iot.hamburg.de/v1.1/Datastreams%282421%29/Observations) an der Willy-Brandt-Straße. Am 21.12.2026 um 12:22:52 UTC ergab die Schätzung 12:23:31 bis 12:24:12 UTC. Der folgende gemessene Wechsel auf Grün erfolgte um 12:23:27, der Wechsel auf Gelb um 12:24:17 UTC. Dies ist ein Einzelbeispiel. Die tatsächliche Genauigkeit bei adaptiver Steuerung und unter realen Verkehrsbedingungen ist unbekannt.

Mit `dart run tools/live_probe.dart 2421` lässt sich der Abruf ohne Positionsdaten wiederholen. Je nach Schaltfolge und Tageszeit ist nur ein Vergleichstempo möglich.

* Bei simulierter Fahrt Richtung Norden wurde die Ampel Caffamacherreihe / Valentinskamp etwa 95 m vor der Haltelinie zugeordnet.
* Die Suche nach Hamburg Rathaus lieferte einen Treffer bei Photon. Eine berechnete OSRM-Route wurde mit gespeicherten Stützpunkten bis zum Ziel durchlaufen.
* Die Android-Tests übergaben Google-Maps-Links mit `ACTION_SEND` bei geschlossenem und geöffnetem PrioCar. Sie prüfen die Übergabe an PrioCar. Ein automatisches Auslesen der laufenden Maps-Navigation ist nicht vorgesehen.
* Die Kameraanzeige funktionierte bei simulierter Position an der Amsinckstraße in Hamburg und der Otto-Braun-Straße in Berlin. Der Hamburger Straßenname stammt aus dem mitgelieferten Bestand. In Berlin lieferte der Android-Geocoder einen Namen. Je nach Gerät kann er fehlen.

## Android-Schnittstelle für Kameras

Ein separater Offline-Emulator testete die Schnittstelle mit Blitzer.de Dash 138. Beide Apps hatten verschiedene Android-UIDs und denselben Signaturschlüssel. Testcode im Prozess von PrioCar fragte die Schnittstelle nach einer synthetischen GPS-Meldung des Dash-Warnmoduls ab.

Ohne Freigabe war das Ergebnis leer. Nach Freigabe und neuer Meldung ließen sich alle sechs Felder der ausgewählten Kamera lesen. Widerruf, Vorbeifahrt, Wechsel auf eine Baustellenmeldung, GPS-Ausfall und Stoppen des Warnmoduls entfernten die Meldung. Eine andere App mit passender Signatur und abweichendem Paketnamen wurde abgewiesen.

Der frühere Test prüfte die Android-Schnittstelle mit der signierten PrioCar-APK 2.0.0 (Build 20000). Auch nach einem Prozessneustart war die Freigabe ausgeschaltet. Die sichtbaren Kartenpunkte der Bildschirmaufnahmen sind aus dem Offline-Bestand. Ein vollständiger Test mit einer realen mobilen Dash-Warnung, einem physischen Telefon und echten Fahrzeugbewegungen steht aus.
