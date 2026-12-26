# Android Auto und Handy-Anzeige mit PrioCar

PrioCar Navi zeigt auf der Karte den blauen Pfeil oder dein [ausgewähltes Fahrzeug](vehicles.md). Die [Lackierung](vehicles.md#lackierungen) wählst du am Handy unter **Fahrt & Daten → Fahrzeug**. Sie bleibt auch in der [Nahansicht](#nahansicht) erhalten. Wenn die passende Live-Ampel bekannt ist, erscheint daneben ihr Signal.

Auf dem Handy öffnest du **Fahrt & Daten** über das Reglersymbol in der Suchleiste oder bei laufender Standardroute über **⋮**. Wähle oben **Android Auto**. Die Anleitung für das Vollbild findest du dort unter **PrioCar Navi · Vollbild**.

In der Zielsuche kann **Fortsetzen** das letzte unterbrochene Ziel anbieten. Ein bestätigter Halt vor dem Trennen kann einen **Parkplatz** hinterlegen. Bei knapper gemeldeter Reichweite kannst du vor dem Start der Standardroute einen Tank- oder Ladestopp prüfen. Der Host muss die jeweilige Fahrzeugfunktion und die Ansicht unterstützen. [Bedingungen und Datenquellen](vehicle-inputs.md)

Unter **Fahrzeugdaten** siehst du die aktive [Tempoquelle](vehicle-inputs.md#tempoquelle). Das GPS-Tempo hat Vorrang. Das funktioniert auch bei direkter Installation auf dem Android-Radio. Im Hauptfenster von PrioCar Navi kann Android Auto das Fahrzeugtempo und die Restreichweite liefern. Du kannst die Berechtigungen dafür einzeln erteilen. Die [Übersicht der Schnittstellen](vehicle-inputs.md) erklärt, an welchem Gerät ein zusätzlicher Empfänger angeschlossen sein muss.

| Ansicht | Wo starten? | Was ist zu sehen? |
|---|---|---|
| **PrioCar Navi** | Im App-Menü von Android Auto | Karte in der verfügbaren Fläche, Ampel und auf Wunsch eine Route mit Abbiegehinweisen. Musik kann weiterlaufen. |
| **Handy-Benachrichtigung** | In PrioCar unter **Fahrt & Daten → Android Auto** | Kurztext für Ampel und Blitzer. Aufgeklappt zeigt sie die Live-Grafik. Der Musikplayer bleibt frei. |
| **Medienkarte** | In der Handy-Benachrichtigung, in PrioCar oder im Medienmenü des Autos | Zeit, Tempo und optionale Kamerazeile im Medienplayer des Handys und in Android Auto. Belegt den Medienplatz. |
| **Widget** | In der Widget-Auswahl des jeweiligen Hosts, falls angeboten | Kompakte Anzeige ohne Wiedergabetasten. |

## Auf dem Handy ohne Android Auto

<img src="screens/notice-compact.png" width="36%" alt="PrioCar mit Grün in 18 Sekunden und einem Blitzer in 240 Metern"> <img src="screens/notice-art.png" width="36%" alt="Ausgeklappte Fahrtanzeige mit Grafik für Ampel, Tempo und Blitzer">

Beide Ansichten vom 26. Dezember 2026 zeigen dieselbe simulierte Fahrt auf Android 16. Eingeklappt liest du die wichtigsten Werte. Zum Einblenden der Grafik tippst du auf den Pfeil am Hinweis. Das Zeichen ≈ kennzeichnet eine unsichere Prognose.

<details>
<summary>Ältere Aufnahmen der Einrichtung und der Medienkarte</summary>

<img src="screens/auto-preview.png" width="31%" alt="PrioCar mit der Taste Fahrtanzeige starten"> <img src="screens/phone-notification.png" width="31%" alt="Aufgeklappte Benachrichtigung mit Ampel, Tempo und Kamerahinweis sowie den Tasten Medienkarte und Beenden"> <img src="screens/phone-player.png" width="31%" alt="Dieselben Fahrdaten im Android-Medienplayer mit Pausentaste">

Die Handy-Aufnahmen stammen aus PrioCar 2.6.2 vom 22. Dezember 2026. Sie zeigen die Einrichtung, die aufgeklappte Benachrichtigung und den Medienplayer auf Android 16 ohne verbundenes Fahrzeug. Unter Android 13 zeigen zwei weitere Aufnahmen den [Medienplayer](screens/phone-player-13.png) und die [Benachrichtigung nach der Pause](screens/phone-paused-13.png).

</details>

1. Bei genauem Standort startet die Fahrtanzeige mit den voreingestellten Hintergrundansichten von selbst. Ist sie aus, im Stand unter **Fahrtanzeige auf dem Handy** auf **Fahrtanzeige starten** tippen. Läuft das Hamburg-Beispiel, zuerst **Beispiel beenden und GPS starten** wählen. Den genauen Standort und Benachrichtigungen erlauben.
2. Vom oberen Bildschirmrand nach unten wischen. Die Benachrichtigung **PrioCar** zeigt verfügbare Ampel- und Blitzerhinweise. Die erste Zeile nennt zum Beispiel „Grün in 18 s · max. 32 km/h“, darunter steht „Blitzer · 240 m“. Klappe die Benachrichtigung auf, um die Live-Grafik mit Straßennamen und Richtung zu sehen. Dieselben Daten erscheinen wie im Medienplayer. Der normale Hinweis nimmt keinen Audiokanal in Anspruch. Android bestimmt die Darstellung und kann bei wenig Platz einzelne Angaben kürzen.
3. Für die Anzeige im Medienplayer **Medienkarte** antippen oder in der App **Medienkarte starten** wählen. Android zeigt den Player je nach Gerät bei den [Schnelleinstellungen](https://developer.android.com/media/implement/surfaces/mobile). Falls mehrere Player aktiv sind, zwischen den Karten wischen. Die normale Benachrichtigung lässt den Medienplatz für Musik frei.
4. **Pause** wechselt zurück zur normalen Benachrichtigung. **Beenden** in der Benachrichtigung oder **Fahrtanzeige beenden** in der App beendet die Sitzung. Der Standortdienst für die geöffnete App oder eine laufende Vollbildnavigation ist unabhängig davon.

Wenn sich die Werte ändern, aktualisiert sich die Grafik. Sobald die Daten veraltet sind, verschwinden Bild und Werte. Deine Musik-App musst du dafür weder verlassen noch pausieren. Während einer Ansage kann die getrennte Sprachführung die Lautstärke vorübergehend senken.

Bei **Benachrichtigungen gesperrt** auf **In Android freigeben** tippen. Prüfe sowohl die Freigabe für PrioCar als auch die Kategorie **Fahrtanzeige**. Während der Fahrtanzeige laufen GPS und die gewählten Datenquellen im Hintergrund weiter. Je nach Geräteeinstellungen kann der Medienplayer auch bei gesperrtem Handy Standortinformationen wie einen Straßennamen zeigen.

## Vollbild mit PrioCar Navi

<img src="screens/projection-800x480.png" width="49%" alt="Helle Karte mit roter Ampel und Countdown auf einer 800 mal 480 Pixel großen Zeichenfläche"> <img src="screens/projection-1280x720.png" width="49%" alt="Nachtkarte mit grüner Ampel und Tempoangabe auf der größeren Zeichenfläche">

Die Spitze der roten Zielmarke sitzt am Ende der Beispielroute. Der [blaue Pfeil, die Ampel und die Kamera](design.md#kartenmarkierungen) verwenden dieselben Symbole wie auf dem Handy. Das rote Dreieck mit dem weißen Stern schwebt über dem Blitzer. Neben der Entfernungsangabe bleibt es ruhig.

Diese Aufnahmen zeigen die Kartenfläche von PrioCar 2.27.0 vom 23. Dezember 2026 im Android-16-Emulator. Standort, Route, Ampel und Kamera sind Testdaten. Die [Bedienelemente, Abbiegehinweise und Ankunftszeit](https://developer.android.com/training/cars/apps/navigation) ergänzt der Android-Auto-Host. Dessen Leiste, Bildschirmaufteilung und Darstellung im Fahrzeug sind hier nicht abgebildet. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

Bei knapper Fläche verkürzt PrioCar die Abbiegehinweise. Die deutsche Sprachansage bleibt vollständig. Auf kleinen Kartenflächen haben Zeit, Tempo und Entfernung Vorrang vor den zusätzlichen Zeilen zur Ankunft und zum Straßennamen. Die Kartenquellen stehen in der unteren Ecke.

### Im Hintergrund

Öffne **Fahrt & Daten → Im Hintergrund** auf dem Handy. Wenn eine automatische Anzeige verfügbar und eingeschaltet ist, kann bei der ersten präzisen GPS-Position auch ohne Routenführung die Fahrtanzeige starten. Damit bleibt die Ortung beim App-Wechsel aktiv. Android zeigt dafür eine Dienstbenachrichtigung, sofern erlaubt. Ein laufendes Hamburg-Beispiel und eine reine Verbindung über Android Auto starten keine Anzeige am Telefon. PrioCar fordert keine allgemeine Berechtigung für den Standort im Hintergrund an.

**Bild im Bild** ist voreingestellt. Wechsle vom Handy zum Startbildschirm. Im schwebenden Fenster stehen die aktuelle Ampelphase und die Blitzerentfernung. Bei einer Route kommen Manöver, Abstand und verfügbare Spurhinweise dazu. Hell markierte Spuren passen zum Manöver. Steht dort „Spurwahl“, gehört die Markierung zu einer früheren Kreuzung. Verschiebe oder vergrößere das Fenster mit den Android-Gesten. Android entscheidet über Größe, Verfügbarkeit und Schließen.

**Statusleiste** ist unabhängig davon eingeschaltet. Ab Android 16 fordert PrioCar bei einer laufenden Fahrt im Hintergrund eine Live-Benachrichtigung an. Das einfarbige Blitzersymbol mit „240m“ bedeutet 240 Meter bis zum aktuellen Blitzerhinweis. Alternativ zeigt 🔴18s eine rote Ampel mit 18 geschätzten Sekunden bis Grün. Bei 🟢14s sind es noch etwa 14 Sekunden Grün. Das Zeichen ≈ kennzeichnet eine unsichere Prognose. Der Strich steht für einen fehlenden Hinweis. Die Messung vor Ort hat Vorrang. „Live-Benachrichtigungen erlauben“ führt zu den Android-Einstellungen. Hersteller und System bestimmen, ob und wo der Text erscheint und welche Zeichen Platz haben. Bei gleichzeitigem Bild im Bild kann Android den Text ausblenden und nur das Symbol zeigen. In der Kamera-Kapsel und im schwebenden Fenster ist dasselbe rote Dreieck mit weißem Blitz zu sehen wie auf der Karte. Die aufklappbare Fahrtbenachrichtigung bleibt unabhängig verfügbar.

**Kamera-Kapsel** ersetzt den kurzen Hinweis oben. Gib dafür nur auf Wunsch das Einblenden über anderen Apps frei. Der dunkle Streifen zeigt links die Ampel, rechts den Blitzer. Bei einer seitlichen Kamera, breiten Aussparung oder zu wenig Platz rückt er unter die Statusleiste. Je nach System können weitere Statussymbole hineinragen. Apps oder das System können Einblendungen unterdrücken. PrioCar liest weder fremde Inhalte noch Eingaben und nimmt keine Berührungen über die Kapsel entgegen. Personen mit Blick aufs Display können die Hinweise über anderen Apps sehen. Das [Beispiel mit Kamera-Kapsel und kleinem Fenster](screens/drive-capsule.png) zeigt simulierte Werte auf einem Android-17-Emulator.

**Beenden** in der Benachrichtigung stoppt die Fahrtanzeige für diese Sitzung. Du kannst sie manuell wieder starten. Für den dauerhaften Verzicht deaktiviere „Bild im Bild“ und wähle für den oberen Rand „Aus“. Wenn Android Auto verbunden bleibt, kann dessen Navigation weiter GPS verwenden.

### Karte in Android Auto bedienen

Mit **+** und **−** änderst du den Maßstab, während die Karte dem Fahrzeug folgt. Die vierte Kartentaste wechselt bei aktiver Route von der Fahransicht zur **gesamten Route**, dann zur **restlichen Route** und zurück zur **Fahransicht** mit dem vorherigen Maßstab. Das Symbol zeigt die jeweils nächste Aktion. Ohne verbleibenden Abschnitt entfällt die zweite Übersicht.

Verschiebst du die Karte in der Fahransicht, bleibt der Ausschnitt stehen. Das Fadenkreuz bringt dich wieder zum Fahrzeug. Welche Tasten und Gesten verfügbar sind, bestimmt Android Auto. Auf dem Handy gibt es dafür zwei [eigene Tasten](navigation.md#zoom-und-routenübersicht).

### Nahansicht

<p>
  <img src="screens/projection-day-model.png" width="49%" alt="Roter Golf 6 R auf der projizierten Karte mit Route, Ziel und Ampel">
  <img src="screens/projection-night-orbit.png" width="49%" alt="Gedrehte Nahansicht bei Nacht mit Scheinwerfern auf der Fahrbahn">
</p>

Die beiden Aufnahmen zeigen die Kartenfläche von PrioCar 2.30 im Android-16-Emulator am 25. Dezember 2026. Fahrzeugposition, Route, Ampel und Kamera sind simuliert. Die rechte Aufnahme entstand zwölf Sekunden nach dem Drehen im Stand. Kartendaten © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright).

Wähle am Handy unter **Fahrt & Daten → Fahrzeug** ein 3D-Modell. In **PrioCar Navi** öffnet **360°** die Nahansicht auch ohne Route. Bei einer Standardroute startet sie im Stand auch automatisch zu Beginn und am Ende der Route. Die Kamera braucht rund 72 Sekunden für eine Runde und dreht sich weiter, bis du anfährst, die Ortung veraltet oder du **Zur Karte** wählst. Dann gleitet sie zurück in die Fahransicht.

Eine während der Fahrt manuell geöffnete Ansicht dauert bei aktueller, genauer Position und gültigem Tempo höchstens zehn Sekunden. **Bei Rot einblenden** startet den Rundblick automatisch beim erkannten Halt vor einer passenden Live-Ampel. **Bis zum Anfahren zeigen** hält ihn auch bei Grün offen, solange du stehst und die Daten aktuell bleiben. [Beide Optionen](vehicles.md#an-einer-roten-ampel) sind anfangs eingeschaltet. Beachte immer die Ampel auf der Straße.

**Blickwinkel im geparkten Auto einstellen.** Ziehe in der Nahansicht mit einem Finger seitlich, um das Fahrzeug von einer anderen Seite zu sehen. Ziehe nach oben oder unten, um die Neigung zu ändern. Nach dem Loslassen hält die Kamera den gewählten Winkel. Die Geste funktioniert nur, wenn der Android-Auto-Host Scrollbewegungen an die App weiterleitet.

**Wenn die Taste fehlt**, wechsle aus der Routenübersicht zurück in die Fahransicht oder zentriere die Karte mit dem Fadenkreuz. Die Nahansicht braucht ausreichend Platz neben den Fahrhinweisen. Der Host bestimmt, welche Tasten erscheinen. Bei ausgeschalteten Systemanimationen entfällt die automatische Kamerafahrt.

**Einschränkung der privaten Version.** Googles [Qualitätsanforderung SA-1 für Auto-Apps](https://developer.android.com/docs/quality-guidelines/car-app-quality) lässt als Ausnahme nur fahrrelevante Canvas-Animationen im geparkten Fahrzeug zu. Diese Ausnahme deckt den animierten Rundblick während der Fahrt oder beim Halt an einer roten Ampel nicht ab. Der Host kann die Funktion sperren und Google Play die Verteilung der App einschränken.

### Was muss das Radio unterstützen?

Die App läuft auf dem Smartphone. Das Radio muss [Android Auto empfangen können](https://support.google.com/androidauto/answer/6348019?hl=de). Wenn Google Maps bereits über Android Auto vom Telefon auf das Display kommt, ist das die richtige Verbindungsart. Eine lokal auf dem Radio laufende Maps-App allein bestätigt das nicht. Die APK benötigt mindestens Android 8.0. Ein eigenständiges Android-4.4-Radio kann sie nicht installieren. Für Android Auto gelten zusätzlich Googles aktuelle Anforderungen an das Telefon.

### Installation und Freigabe

Android Auto verlangt für Apps mit der Car App Library im echten Fahrzeug [eine vertrauenswürdige Installationsquelle](https://developer.android.com/training/cars/testing#unknown-sources). Eine direkt installierte APK kann die Medienkarte anbieten, während der Navigationseintrag fehlt. Die Entwickleroption „Unbekannte Quellen“ gilt nicht für **PrioCar Navi**. Prüfe auch die Einstellung **Launcher anpassen** in Android Auto.

Google nennt [Interne App-Freigabe](https://support.google.com/googleplay/android-developer/answer/9844679?hl=de) und einen internen Testtrack für berechtigte Play-Console-Projekte. Nur Dateien hochladen, für die die erforderlichen Rechte vorliegen. Das aus diesem Repository mit `flutter build appbundle --release` gebaute Standardpaket enthält kein privates Kameramodul. Die interne App-Freigabe signiert Apps neu. Ein anderer Signaturschlüssel kann das Update über eine lokale Installation verhindern. Für die optionale [Routes API](navigation.md#verkehr-und-routes-api-einrichten) muss die API-Beschränkung zur **installierten** Signatur passen.

### Im Stand einrichten und losfahren

1. PrioCar auf dem Handy einmal öffnen, **Standort verwenden** wählen und den genauen Standort erlauben. Im Hamburg-Beispiel zuerst **Zum GPS** antippen. [Einrichtung am Handy in Version 2.6.2](screens/car-setup.png)
2. Das Smartphone mit Android Auto verbinden. Im App-Menü **PrioCar Navi** wählen. Über die Apps-Schaltfläche oder das App-Symbol zur großen Ansicht wechseln. Die verfügbare Fläche bestimmt das Auto. **Fahrtanzeige starten** ist hierzu nicht erforderlich.
3. Ohne Ziel folgt die Karte der Fahrt. Unter **Ziel suchen** erscheinen bis zu fünf Vorschläge aus [deinen Orten und deinem Zielverlauf](../README.md#ziele-speichern-und-wiederfinden). Tippe auf ein Ziel und wähle **Route starten** oder **Routen vergleichen**. Während der Navigation findest du **Routen vergleichen** und **Ziel suchen** unter **Routen**. Erst wenn du eine der angebotenen Routen auswählst, ersetzt PrioCar die aktive Strecke. Beim Tippen erscheinen lokale Treffer zuerst. Ab zwei Zeichen kann PrioCar nach einer kurzen Pause [weitere Vorschläge](navigation.md#vorschläge-beim-tippen) ergänzen. Online gehen Suchtext und gegebenenfalls dein ungefährer Standort an Photon. Ein übergebener Zielpunkt aus einem Navigations-Intent kann ebenfalls zur Auswahl erscheinen. Eine laufende Standardroute des Handys wird übernommen. Wenn eine andere Navi-App die aktive Führung übernimmt, beendet PrioCar die eigene Route.
4. Bei Bedarf [den Kartenausschnitt ändern](#karte-in-android-auto-bedienen). Bei einer Abweichung **Neu berechnen** wählen. **Ansagen an** nutzt eine installierte deutsche Offline-Stimme für den nächsten Abbiegehinweis. **Stumm** schaltet die Ansagen wieder aus.
5. **Route beenden** führt zur freien Fahrt zurück. **Schließen** beendet die Ansicht. Eine separat gestartete Medienkarte oder Fahrtanzeige lässt sich unabhängig davon beenden.

Wenn Android nur den ungefähren Standort freigegeben hat, öffne auf dem Handy **Einstellungen öffnen → Berechtigungen → Standort** und aktiviere den genauen Standort. Die Bezeichnungen hängen vom Hersteller ab.

Auf der Karte siehst du die am Handy geplanten [Zwischenstopps](planner.md#android-auto). Das Schild unten links zeigt während der Navigation und bei freier Fahrt das für die aktuelle Straße hinterlegte [Tempolimit](planner.md#tempolimits) in km/h. In der Routenübersicht und auf der Medienkarte erscheint das Schild nicht.

Wähle am Handy unter **Fahrt & Daten → Grafik & GPS** die [Kartenansicht](map-layers.md) und schalte bei Bedarf **Verkehrslage** ein. **PrioCar Navi** verwendet die Standardkarte mit MapLibre. Satellitenbilder, Gelände und [Verkehrsfarben](map-layers.md#verkehrslage) sind online verfügbar. Ohne Schlüssel siehst du die gemeldete Verkehrslage in Hamburg und Teilen des Umlands, Köln, Bordeaux, Nantes und Barcelona.

Für weitere Länder kannst du am Handy unter **Fahrt & Daten → Grafik & GPS → Verkehrsdaten** deinen [TomTom-Schlüssel](map-layers.md#international-mit-tomtom) speichern. Dann bezieht die Karte im Auto ihre Verkehrsfarben ausschließlich von TomTom. Je nach Tarif und Nutzung können Kosten entstehen. Entferne den Schlüssel, um wieder die städtischen Quellen zu verwenden.

Bei einer GPS-Unterbrechung pausieren die Abbiegehinweise und Ansagen. **Route beenden** bleibt verfügbar. Sobald wieder ein aktueller Standort vorliegt, setzt PrioCar die Führung fort. **Abbrechen** verwirft eine im Auto gestartete Neuberechnung und lässt die bisherige Route bestehen. Eine Berechnung vom Handy lässt sich dort mit **Verwerfen** abbrechen.

PrioCar Navi nutzt die Standardkarte. Online kommen Suchergebnisse von Photon und Routen je nach [Routenoptionen](route-options.md) von OSRM oder Valhalla. Lade [Offlinekarten](offline.md) vor der Fahrt auf dem Handy. Im Offline-Modus stehen im Auto dieselben gespeicherten Kartenausschnitte und die lokale Autoroutenberechnung mit BRouter zur Verfügung. PrioCar schätzt die [Restzeit je Streckenabschnitt](route-options.md#ankunftszeit-am-ziel). Bei genügend eigenen Vergleichsfahrten und bestätigten Halten kann die nächste Ampel die Ankunftszeit verändern. Der Host erhält einen einzelnen Zeitwert.

Der [Routenvergleich im Auto](planner.md#android-auto) bietet bis zu drei Wege als Liste an. Ein Tipp auf einen Vorschlag startet ihn direkt. Eine laufende Fahrt behält die noch offenen Zwischenstopps. Am Handy kannst du die Reihenfolge der Stopps ändern, graue Linien antippen und die geschätzten Ampelstopps vergleichen. Bei gespeicherten Orten gilt die bevorzugte [Einfahrt](commute.md#eine-einfahrt-statt-der-hausadresse-wählen). PrioCar behält den gewählten Weg auch bei aktiver [Routes API](navigation.md#verkehr-und-routes-api-einrichten).

Das Telefon berechnet die [Verkehrsschätzung](map-layers.md#verkehr-auf-der-route) auch für die Fahrt in Android Auto. Eine aktivierte Google-Abfrage kann dabei Einheiten verbrauchen und Kosten verursachen. Die offenen Daten der fünf Städte lassen sich im selben Menü unabhängig einstellen. Zeigt **PrioCar Navi** eine passende Alternative an, übernimmt ein Tipp auf die Zeitersparnis den Vorschlag. **Route behalten** verwirft ihn.

Während einer Sitzung können Standort und die gewählten Datenquellen bei gesperrtem Telefon aktiv bleiben. Bei fehlender Standortfreigabe oder gesperrtem Dienst PrioCar im Stand am Handy öffnen und **Erneut prüfen** im Auto antippen. Veraltete Werte verschwinden. Unterstützte Kombiinstrumente erhalten eine eigene Karte ohne Warnkarte. Ein Test in einem realen Fahrzeug steht aus.

## Medienkarte und Widget

<img src="screens/panel-red.png" width="38%" alt="Rote Ampel, 18 Sekunden bis Grün und höchstens 32 km/h, Kamera in 240 Metern Richtung Nordost"> <img src="screens/panel-green.png" width="38%" alt="Grüne Ampel, 14 Sekunden bis Rot und mindestens 23 km/h">

Die Bilder von Medienkarte und Widget zeigen PrioCar 2.27.0 vom 23. Dezember 2026 mit Beispieldaten. Die folgenden breiten Bilder verwenden dieselbe Zeichenfunktion wie das Widget. Wie viel davon im Fahrzeug sichtbar bleibt, bestimmt Android Auto.

<img src="screens/widget-red.png" width="49%" alt="Breites Widget mit Zeit, Tempo und Kamerahinweis"> <img src="screens/widget-green.png" width="49%" alt="Breites Widget ohne Kamerahinweis">

### Kompakte Anzeige starten

[Ansicht auf dem Handy in Version 2.6.2](screens/auto-preview.png)

1. In **Fahrt & Daten** unter **Ampeln** die **Obergrenze der Temposchätzung** prüfen. Dann **Android Auto** öffnen. Solange die Fahrtanzeige aus ist, kannst du unten unter **Vorschau · Beispieldaten** zwischen **Rot** und **Grün** wechseln. Die Vorschau läuft ohne Internet und sendet keine Beispielwerte ans Auto.
2. Falls das Hamburg-Beispiel aktiv ist, zuerst beenden. Den genauen Standort erlauben und bei Bedarf **Fahrtanzeige starten** wählen. Die Vorschau wechselt auf **Medienkarte · Live**. Klappe **Anzeige im Auto einrichten** auf, um die Anleitung zu lesen.
3. Wenn Android Auto eine Widget-Auswahl anbietet und PrioCar darin erscheint, **PrioCar** auswählen. Das [Widget für Autos](https://developer.android.com/design/ui/cars/guides/flows/widgets) kann auch auf dem Android-Startbildschirm platziert werden. Im Widget gibt es keine Wiedergabetasten.
4. Alternativ die **Medienkarte** verwenden. Auf dem Handy **Medienkarte starten** antippen oder im Fahrzeug **PrioCar → Fahrt → Live-Anzeige** wählen und Play drücken. Falls Google Maps im Vollbild läuft, über die Schaltfläche für die geteilte Ansicht in der Android-Auto-Leiste zum [Dashboard](https://support.google.com/androidauto/answer/6348063?hl=de) wechseln. Die Medienkarte ist stumm und kann den Platz der Musik-App belegen. Android Auto entscheidet über Aufteilung, Zuschnitt, Steuerelemente und Aktualisierungsrate. Manche Fahrzeuge zeigen die Grafik klein, unscharf als Hintergrund oder gar nicht. Deshalb liefert PrioCar zusätzlich zwei Textzeilen.
5. Die Medientaste **Pause** löscht die Medienkarte. Das separate Widget und GPS bleiben aktiv. Um die Fahrtanzeige ganz zu stoppen, **Fahrtanzeige beenden** auf dem Handy oder **Beenden** in der Benachrichtigung wählen. Die Benachrichtigung erfordert gegebenenfalls eine Freigabe. Bei geöffneter Handy-App läuft die normale Standortanzeige weiter.

Bei selbst installierten APKs kann Android Auto die Medien-App ausblenden. Google beschreibt den [Test mit unbekannten Quellen](https://developer.android.com/training/cars/testing#unknown-sources) in den Android-Auto-Entwicklereinstellungen. Diese Option betrifft auch andere Apps. Nach dem Test wieder ausschalten. Die Medienkarte ist ein experimenteller Weg für den privaten Build. Die Darstellung in einem echten Fahrzeug ist noch ungeprüft.

## So liest du die Anzeige

Ab 2.8.0 kennzeichnen ein Symbol und eine leichte Tönung im Ampelfeld von Medienkarte und Widget die [erwartete Ankunft bei gleichbleibendem Tempo](arrival.md). Der Punkt zeigt die gemeldete Farbe. PrioCar Navi zeigt den Hinweis an der nächsten Ampel. Bei stockendem Verkehr entfallen Tönung und Ton. Den optionalen **Ton bei Grün** schaltest du auf dem Handy in **Fahrt & Daten** unter **Ampeln** ein. Die älteren Abbildungen zeigen diese Ergänzungen noch nicht.

| Feld | Bedeutung |
|---|---|
| Punkt | Die zuletzt gemeldete Ampelfarbe. Die Meldung kann mehrere Sekunden alt sein. |
| Bis Grün | Geschätzte verbleibende Zeit bis zum Beginn der nächsten Grünphase. |
| Max. km/h | Größtes theoretisches Durchschnittstempo, mit dem man voraussichtlich frühestens bei Grün an der Haltelinie ankommt. |
| Bis Rot | Geschätzte Zeit bis Rot einschließlich Gelb. |
| Min. km/h | Rechnerisch nötiges Durchschnittstempo, um die Haltelinie noch vor Beginn von Gelb zu erreichen. |
| Kamera | Nur bei aktivierter Kameraquelle und passender Meldung. Entfernung in Metern, verfügbarer Straßenname und gegebenenfalls die überwachte Fahrtrichtung. „NO“ steht für Nordost. |

Ein goldenes **≈** kennzeichnet unsichere Zeiten und Geschwindigkeiten. Beispiel bei Rot mit unterschiedlich langen Grünphasen und ähnlichen Wartezeiten bis zum nächsten Grün.

<img src="screens/widget-uncertain.png" width="57%" alt="PrioCar schätzt 20 Sekunden bis Grün und höchstens 11 km/h">

Das Bild stammt aus dem Android-Test mit vorgegebenen Werten für PrioCar 2.4.0 vom 22. Dezember 2026. Die Anzeige im Fahrzeug braucht eine berechenbare Ober- oder Untergrenze. Das [Vergleichstempo und der Durchschnitt einschließlich Halt](forecast.md) bleiben auf dem Handy.

**Die echte Ampel und die Verkehrsregeln haben Vorrang.** Die Zeiten sind Schätzungen aus den letzten Schaltungen. Nie beschleunigen, um eine Ampel noch zu erreichen. Bei Grün entfällt das Tempo unter anderem, wenn eine Beschleunigung nötig wäre oder weniger als sechs Sekunden bis zum geschätzten Gelbbeginn bleiben. Zu alte, widersprüchliche oder ungenaue Daten ergeben einen Strich. Auch die eingestellte Obergrenze kann eine Anzeige verhindern. Fehlt ein verwertbares [Messtempo](vehicle-inputs.md#tempoquelle), kann der Countdown ohne Tempoangabe weiterlaufen.

PrioCar prüft die Anzeige alle 500 ms und sendet sichtbare Änderungen weiter. Ganze Sekunden können über zwei Takte gleich bleiben. Für die aktuelle Zufahrt [empfängt PrioCar Signalwechsel direkt](forecast.md#wann-sieht-priocar-einen-wechsel) und prüft zusätzlich alle 500 ms nach. Die App fordert GPS je nach [Leistungsmodus](design.md#grafik-und-gps) alle 250 oder 500 ms an. Mobile Kameradaten haben einen eigenen Aktualisierungsrhythmus.

Während der Fahrtanzeige bleibt der Standortdienst auch im Hintergrund aktiv. Die gewählten Datenquellen laufen weiter. Widget, Mediensitzung und Systemoberflächen können Rückschlüsse auf den Standort erlauben. Die ursprünglichen Bilder werden nur im Arbeitsspeicher bereitgestellt. [Kameradaten und Datenschutz](../README.md#kameras)

In Deutschland dürfen Fahrzeugführende die Kamerawarnung während der Fahrt nicht verwenden. Vor der Fahrt ausschalten. [§ 23 Abs. 1c StVO](https://www.gesetze-im-internet.de/stvo_2013/__23.html)
