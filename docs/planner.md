# Route planen und unterwegs ändern

Tippe neben dem Suchfeld auf **Route planen**. Auf kleinen Displays siehst du **Route** oder das blaue Wegweisersymbol. Wenn du bereits ein Ziel ausgewählt hast, übernimmt der Planer dieses Ziel. Du kannst auch direkt in der Zielvorschau **Stopp hinzufügen** wählen. Als Start ist dein Standort vorausgewählt. Tippe auf die erste Zeile, um einen Ort aus dem Verlauf, der Suche oder der Karte zu wählen. Bei selbst gesetzten Kartenpunkten siehst du die Koordinaten unter dem Namen.

**Sofort losfahren**

Mit Ziel und aktueller GPS-Position kannst du unten direkt auf **Starten** tippen. Die Schaltfläche bleibt beim Scrollen sichtbar. **Route ansehen** öffnet die Karte zur Kontrolle. Tippe dort oben auf Start und Ziel, um den Plan zu bearbeiten. Unten kannst du einen Stopp einfügen, ab deinem aktuellen Standort verfügbare Routen vergleichen oder losfahren. Für die Abbiegehinweise ziehst du das Zeitfeld nach oben.

**Start und Ziel tauschen** wechselt nur die beiden Endpunkte. Die Zwischenstopps behalten ihre Reihenfolge. War dein Standort der Start, wird die Position beim Tauschen als festes Ziel übernommen.

Du kannst den Weg ab einem anderen Ort auch ohne GPS ansehen. Aktiviere bei Bedarf **Standort verwenden** direkt in der Planung. Deine Eingaben bleiben erhalten. Für die Navigation brauchst du eine aktuelle GPS-Position. Liegt der bewusst gewählte Start weiter entfernt, bietet die Vorschau **Mit Anfahrt starten** an. Die angezeigte Dauer gilt für die geplante Strecke. Die Anfahrt wird beim Start berechnet. Die frühere 35-Meter-Grenze für die Wahl des Starts entfällt. Wähle **Aktueller Standort**, um wieder ab GPS zu planen und Routen zu vergleichen. Ein bereits gewählter Ort bleibt zunächst das Endziel.

<p><img src="screens/manual-points.png" width="245" alt="Zwei frei gewählte Kartenpunkte mit getrennten Zeilen für Start und Ziel"> <img src="screens/manual-preview.png" width="245" alt="Zwei Kilometer durch die Hamburger Neustadt mit Start, Kamerapin und Ziel"></p>

PrioCar 2.30 im Android-16-Emulator am 25. Dezember 2026. Für diese Beispielroute von OSRM wurden beide Punkte ohne GPS auf der Karte gesetzt. Kartendaten © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright).

Am Ampelsymbol blendest du den Verkehrsfluss ein und aus. Wenn die Quellenangabe nach einigen Sekunden verschwindet, erreichst du die Kartendaten und Lizenzen über das Info-Symbol.

## Stopps festlegen

1. Tippe auf **Ziel wählen → Ort auf der Karte auswählen**. Ziehe die Karte so, dass die Spitze der Markierung auf deinem Ziel liegt. Tippe auf **Punkt übernehmen**. Über das Kartensymbol kommst du direkt zu dieser Auswahl.
2. **Zwischenstopp hinzufügen** fügt einen Ort vor dem Endziel ein. **Ziel anhängen** macht den neuen Ort zum Endziel. Möglich sind acht Zwischenstopps plus Endziel.
3. Ziehe die Orte am Griff in die gewünschte Reihenfolge. Über **⋮** kannst du Orte verschieben, auf der Karte ersetzen oder entfernen. Ein Tipp auf den Namen öffnet die Suche.
4. Prüfe bei Bedarf über das Reglersymbol die [Routenoptionen](route-options.md). Die Vorschau zeigt die reine Fahrzeit und die voraussichtliche Ankunft einschließlich Stopps, Parken und Fußweg.
5. **Zurück** öffnet die Planung. **Starten** übernimmt den gezeigten Verlauf. **Mit Anfahrt starten** fügt bei einem weiter entfernten Start eine Fahrt zu diesem Punkt hinzu. Liegen die Anschlüsse auf verschiedenen Fahrbahnen, berechnet der Router eine durchgehende Strecke über den Start und alle Stopps. Ohne Verbindung bleibt die bisherige Fahrt bestehen.

<p>
<img src="screens/planner-start.png" width="36%" alt="Planer mit dem ausgewählten Ziel Planetarium Hamburg und den Tasten Route ansehen und Starten">
<img src="screens/planner-review.png" width="36%" alt="Vorschau der Autoroute am Hamburger Stadtpark mit Zeit, Strecke und direktem Start">
</p>

Simulierter Ausgangspunkt im Hamburger Stadtpark am 26. Dezember 2026. Routing über OSRM und FOSSGIS. Kartendaten © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright).

### Von der Haustür zur Straße

Im Hof oder auf einem Fußweg können der GPS-Punkt und der Beginn der Fahrstrecke auseinanderliegen. Dann zeigt ein gepunkteter Bogen den Abstand zur Straße. Der kleine Ring markiert den Straßenanschluss. Am Ziel kann ein zweiter Bogen den Weg bis zum gewählten Punkt andeuten. Die Bögen zeigen die räumliche Verbindung. Sie prüfen keine Tore, Zäune oder begehbaren Wege. Die Fahrzeit und Entfernung beziehen sich auf die Autoroute.

Bei fehlendem Straßenanschluss kann PrioCar beim selben Routingdienst weitere Kandidaten prüfen. OSRM liefert dafür bis zu vier nahe Straßenpositionen je betroffenem Ende. PrioCar probiert höchstens zwei zusätzliche Routen. Bei Valhalla bleibt das Fahrprofil erhalten. Der zweite Versuch erweitert den Suchradius an den äußeren Enden auf 200 m. Im reinen Offline-Betrieb bleibt die Suche auf dem Gerät. Weiter entfernte Straßenanschlüsse übernimmt die App bis zu 2 km nur mit einer zum tatsächlichen Routenende passenden Bestätigung des Routers. Alle Fahrabschnitte müssen durchgehend verbunden sein.

Solange **Zum Routenstart** angezeigt wird, bleibt dein Standort am GPS-Punkt. Die Strecke zur Straße zählt im Rückblick nicht als Autofahrt. Erst auf der Fahrstrecke schaltet PrioCar die Abbiegehinweise und die automatische Neuberechnung frei. Teilt dein Standort mit dem gewählten Start dieselbe Einfahrt, kann PrioCar die geplante Route direkt übernehmen. Offline prüft die App bei Bedarf den Beginn einer Fahrt zum ersten Stopp.

<p>
<img src="screens/access-start.png" width="36%" alt="Punktbogen vom Standort auf der Großen Festwiese zur ersten Straße">
<img src="screens/access-map.png" width="36%" alt="Gesamte Autoroute mit den Anschlüssen auf der Wiese und am Planetarium">
</p>

Simulierter Standort im Hamburger Stadtpark am 26. Dezember 2026. Routing über OSRM und FOSSGIS. Kartendaten © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright).

Online erhält OSRM oder Valhalla bei FOSSGIS die Koordinaten von Start, Stopps und Ziel bereits für die Vorschau. Bei aktivierter [Routes API](navigation.md#verkehr-und-routes-api-einrichten) fragt PrioCar zusätzlich Google Maps an. [Offline](offline.md#routenoptionen-offline) berechnet BRouter einen Vorschlag auf dem Gerät. Alle Abschnitte müssen im gespeicherten Gebiet liegen.

<p><img src="screens/picker-layers.png" width="245" alt="Gewählter Kartenpunkt in Hamburg mit aufgeklappter Ebenenauswahl"></p>

PrioCar 2.30 im Android-16-Emulator am 25. Dezember 2026 mit einem von Hand gesetzten Punkt. Die [Kartenebenen](map-layers.md) lassen sich wechseln, ohne den Punkt zu verschieben. Kartendaten © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright).

<details>
<summary>Beispiel mit Zwischenstopp aus PrioCar 2.22.1 vom 23. Dezember 2026</summary>

<p><img src="screens/trip-stops.png" width="245" alt="Landungsbrücken vor dem Hauptbahnhof als Stopp einfügen"> <img src="screens/trip-options.png" width="245" alt="Blaue Route mit nummeriertem Stopp, Ziel und Kamerapin"></p>

Simulierter Startpunkt, feste Kamera und Route von OSRM. Kartendaten © [OpenMapTiles](https://openmaptiles.org/) und © [OpenStreetMap-Mitwirkende](https://www.openstreetmap.org/copyright).

</details>

## Abfahrt planen

In der Zielvorschau startet **Abfahrt prüfen** den Vergleich. Für **Zuhause** und **Arbeit** findest du die Uhr neben dem gespeicherten Ort. In der Routenvorschau öffnest du **Verkehr, Abfahrt & Kosten → Abfahrtszeiten vergleichen**. Wenn du Änderungen übernehmen möchtest, beginne mit **Route planen → Abfahrt planen**.

1. Wähle **Ankunft festlegen** für einen Termin. Trage die Zeit zum **Parken**, für den **Fußweg** und deinen **Puffer** ein. Der Puffer bestimmt, ob eine Abfahrt noch passt. Die angezeigte Ankunft enthält nur Fahrt, Aufenthalte, Parken und Fußweg.
2. **Abfahrten vergleichen** prüft jetzt, in 15 und in 30 Minuten. Für einen Termin berechnet PrioCar aus den vorliegenden Fahrzeiten bis zu zwei weitere Abfahrten und prüft sie. Angezeigt wird die letzte geprüfte Abfahrt, die den Puffer einhält. **Termin gefährdet** bedeutet, dass keine der aktuellen Stichproben mehr reicht. Über **Zeiten aktualisieren** kannst du neu rechnen.
3. **Vorsichtig planen** fragt mit aktivierter Routes API ein ungünstiges Verkehrsszenario an. Das Ergebnis ist eine mögliche Entwicklung. Der Termin löst keinen Hintergrundalarm aus.

Ein Rechenbeispiel mit simulierten Zeiten zeigt den Unterschied. Bei Abfahrt um 07:30 Uhr und 35 Minuten Fahrt kommst du um 08:05 Uhr an. Bei Abfahrt um 07:45 Uhr und 26 Minuten Fahrt bist du um 08:11 Uhr da. Neun Minuten weniger am Steuer bedeuten hier sechs Minuten später am Ziel.

Der Vergleich braucht mit Google Maps drei bis fünf Routenanfragen. Bei fehlendem Schlüssel, unvollständiger Antwort oder knappem Tageslimit nutzt PrioCar die eigene Route. Ab fünf passenden [lokalen Vergleichsfahrten](reports.md#zeitvergleiche-und-datenschutz) kann die Dauer je nach Abfahrtszeit variieren. Die vorsichtige Variante nimmt dann den oberen Zeitwert. Ohne Vergleichsdaten dient für spätere Abfahrten die Streckenzeit als Näherung.

### Termine und Reihenfolge

Bei einer wiederaufgenommenen Route kann die Anfahrt zum gewählten Start als zusätzlicher Zwischenstopp erscheinen. Fixiere ihn mit dem Schloss, wenn du diesen Punkt zuerst erreichen möchtest. Für bis zu neun frei sortierbare Stopps berechnet PrioCar lokal die kürzeste Folge nach Luftlinienentfernung. Das Held-Karp-Verfahren speichert dazu für jeden möglichen Ausgangspunkt und jede Menge verbleibender Stopps die kürzeste Reststrecke bis zum festen Ziel. Es genügen höchstens 5.120 Tabellenplätze. Anschließend entscheidet die Fahrtzeit auf den Straßen.

Trage bei den Zwischenstopps den erwarteten **Aufenthalt** ein. PrioCar addiert ihn ab dem nächsten Abschnitt. Die Verkehrsprognose der Gesamtfahrt rechnet für die Zeit im Stand keine neuen Verkehrsdaten aus. Mit dem Schloss fixierst du einen Besuch. Die Optimierung kann nur flexible Stopps vor, zwischen oder nach solchen Terminen tauschen. Das Endziel bleibt fest.

**Reihenfolge prüfen** fragt für jede Gruppe mit mindestens zwei flexiblen Stopps eine Reihenfolge an. Ohne passende Antwort sucht PrioCar auf dem Gerät nach einer kurzen Verbindung der Punkte in Luftlinie. Anschließend vergleicht die App beide vollständigen Fahrten auf der Straße. Nur bei Zeitgewinn erscheint ein Vorschlag. Prüfe den Ablauf und tippe auf **Reihenfolge übernehmen** oder behalte mit **Zeiten und Fixierungen übernehmen** die bisherige Reihenfolge. Die Angaben dienen der Vorschau im Planer.

### Parken, tanken oder laden

* Öffne **Parken am Ziel**. **Parkplätze suchen** fragt mit einem gerundeten Zielpunkt bei Photon nach und zeigt bis zu acht Orte im Umkreis von zwei Kilometern. Mit **Auf Karte wählen** setzt du einen Punkt selbst. Trage die erwarteten Minuten für Parken und Fußweg je Ort ein.
* **Gesamtzeit vergleichen** prüft die direkte Fahrt und bis zu vier vollständige Fahrten mit allen Zwischenstopps. Bei mehr Treffern kann die Google-Routenmatrix die letzte Etappe vorab vergleichen. Dabei zählt jedes Ziel einzeln. Ohne Matrix dienen eigene Punkte und die Nähe zum Ziel zur Vorauswahl. Ein Beispiel mit sechs Matrixzielen und fünf Routen kostet elf [Geräteeinheiten](navigation.md#verbrauch-und-kosten).
* Über **Als Einfahrt übernehmen** änderst du in der Planung den Anfahrtspunkt für diese Fahrt. Die ursprüngliche Adresse und die übrigen Stopps bleiben erhalten. Die angegebene Entfernung vom Stellplatz zur Adresse ist die Luftlinie.
* Bei [knapper Reichweite](vehicle-inputs.md) kannst du Tankstellen oder Ladepunkte an der Strecke suchen und die Gesamtzeit mit deiner eigenen Warte-, Tank- oder Ladedauer vergleichen. Mit einem Tipp auf die Station prüfst du die Straßenverbindung und die Reichweite bis zum Stopp.

Die Differenz in Minuten bezieht sich auf die Fahrt ohne den zusätzlichen Halt beziehungsweise ohne Parken und Fußweg am bisherigen Ziel. Die eingegebenen Minuten können die Reihenfolge ändern. Freie Stellplätze, Ladeverfügbarkeit, Stecker und Öffnung selbst prüfen.

### Tankstellen auf der Karte

* Ohne Route öffnest du **Ziel suchen → Tankstellen**. Verschiebe die Karte unter dem Kreuz und tippe auf **Hier suchen**. Bei fehlendem Standort kannst du den Bereich auf der Karte wählen. Tippe auf einen Pin oder eine Listenzeile und dann auf **Als Ziel auswählen**.
* Mit einem Ziel im Planer oder im Routenvergleich wählst du **Tankstopp hinzufügen**. Unterwegs findest du die Funktion im Menü **⋮**. Das geht auch ohne Reichweitenwarnung. Wähle bei mehreren Stopps, **vor** welchem Besuch du tanken möchtest. **Als Zwischenstopp einfügen** lässt im Planer das Ziel, die Reihenfolge und die bisherigen Aufenthalte unverändert.
* Der Abstand in der Liste ist die Luftlinie zur Suchmitte. **Umweg prüfen** vergleicht zwei Straßenrouten ab demselben Start mit allen noch geplanten Stopps. Dafür erhält der gewählte Routendienst die Routenpunkte. Prüfe Zufahrt, Fahrstrecke zur Station und Reichweite. Erst **Route mit Tankstopp übernehmen** ändert eine laufende Fahrt. Ein unbekannter Restwert ist keine Zusage, dass du es bis zur Station schaffst.

Ohne Schlüssel fragt die App über Photon mit einer auf 0,02° gerundeten Kartenmitte nach Tankstellen aus OpenStreetMap. Mit Schlüssel bleibt **Ohne Preise · Photon** verfügbar, etwa bei einer Störung. Im Offlinebetrieb entfällt die Stationsabfrage.

#### Persönlichen Schlüssel einrichten

Lies die [Bedingungen von Tankerkönig](https://creativecommons.tankerkoenig.de/) und beantrage bei eigener Berechtigung einen [persönlichen Zugang](https://onboarding.tankerkoenig.de/). Die freie API schließt Mineralölunternehmen, Tankstellen, verbundene Unternehmen und die dafür tätigen IT-Dienstleister aus. Bei einer Sperre wende dich an den Anbieter. Der Demo-Zugang liefert erfundene Preise und wird abgewiesen.

Öffne im Stand **Preise einrichten**. Android speichert den Schlüssel verschlüsselt auf dem Gerät. Über das Schlüsselsymbol kannst du ihn ersetzen oder löschen. **Hier suchen** sendet Schlüssel, Kartenmitte und Radius per HTTPS an Tankerkönig. Wähle bis 25 km. Zwischen zwei Preisabfragen liegt mindestens eine Minute. Das Verschieben der Karte und der Wechsel zwischen **E5**, **E10** und **Diesel** lösen keine weitere Preisabfrage aus.

Die Pins zeigen Euro pro Liter. Ein Strich steht für einen fehlenden Preis. Bei engem Abstand zeigt die Karte einzelne Stationen als Punkte. Zoome hinein oder wähle sie in der Liste aus. Die Öffnungsangabe gilt für den Abruf. Die Quelle liefert keinen Zeitpunkt der letzten Preisänderung. Nach fünf Minuten blendet PrioCar die Preise und die Öffnungsangaben aus, bis du erneut suchst.

**Tankkosten vergleichen** schätzt für geprüfte Stationen die Tankfüllung zuzüglich Kraftstoff für den Umweg und auf Wunsch den Wert der zusätzlichen Fahrzeit. Prüfe Tankmenge, Verbrauch, Vergleichspreis und Zeitwert. Bei 40 Litern und vier Cent weniger je Liter sparst du zunächst 1,60 €. Sechs Kilometer Umweg bei 7 l/100 km und 1,80 €/l kosten rund 0,76 €. Ohne Zeitkosten bleiben rund 0,84 €. Der Filter **Nur geprüfte Stopps mit Preisvorteil** vergleicht mit derselben Tankmenge zum Vergleichspreis ohne Umweg. Er ist zunächst ausgeschaltet.

Preise und Stationsangaben für Deutschland stammen von [Tankerkönig](https://creativecommons.tankerkoenig.de/) über die MTS-K unter [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.de). PrioCar formatiert die Angaben und berechnet Entfernungen und Kosten selbst.

### Rast an der Autobahn

Wähle **Rastplatz suchen** im Planer oder während der Navigation unter **⋮**. Gib die Autobahn ein, etwa A7, und wähle die gewünschte Fahrzeit bis zur Pause. Mit den Filtern kannst du beispielsweise eine Toilette, einen Spielplatz oder einen gemeldeten Ladepunkt verlangen. Der Abruf startet erst mit **Rastplätze suchen**.

Die Autobahn GmbH erhält nur die Autobahnnummer. Der [Stellplatzdienst](https://verkehr.autobahn.de/o/autobahn/A7/services/parking_lorry) richtet sich an Lkw. PrioCar benötigt eine ausdrücklich positive Zahl von Pkw-Stellplätzen. Der [Ladedienst](https://verkehr.autobahn.de/o/autobahn/A7/services/electric_charging_station) ergänzt Standorte in höchstens 250 m Entfernung, wenn Name und Anlagenseite passen. Die Angaben beschreiben Infrastruktur. Freie Plätze, Betriebszustand und passende Stecker sind unbekannt. Fehlt der Ladedienst, bleibt die Suche ohne Ladefilter möglich.

Die Liste berücksichtigt nur Streckenabschnitte, für die der Routendienst die gewählte Autobahn nennt. Sie ordnet Anlagen rechts der Strecke nach der gewünschten Fahrzeit ohne Aufenthalte. **Zufahrt und Umweg prüfen** vergleicht zwei vollständige Straßenrouten ab demselben Start. Der Routendienst erhält Start, Stopps, Ziel und bei der Prüfung die Anlage. Vor der Übernahme müssen die Abfahrt, ein Punkt an der Anlage und die Rückkehr zur Strecke in Fahrtrichtung im berechneten Weg erkennbar sein. Bei unklarer Geometrie, etwa an einem Kreuz, können geeignete Anlagen fehlen. Der gewählte Umweg begrenzt die Übernahme. Prüfe die Richtung und beachte die Schilder vor Ort.

Bei laufender Fahrt muss die Anlage auch noch an der gewählten Strecke vor dir liegen. Für den Umweg rechnet PrioCar ab dem Standort neu. Der übrige Streckenverlauf kann sich dadurch ändern. Der Planer übernimmt die geprüfte Route. Bei einer Änderung im Planer prüft PrioCar die Zu- und Abfahrt erneut. Wenn sie vom geprüften Weg abweichen, entferne den Stopp und suche ihn auf der neuen Strecke erneut. Passt die Anfahrt zu einem selbst gewählten Start nicht an die geprüfte Strecke, plane ab dem aktuellen Standort.

### Hin- und Rückweg prüfen

Öffne **Route planen → Route ansehen** und ziehe die Einzelheiten hoch. **Hin- und Rückweg prüfen** übernimmt den geplanten Weg mit allen Zwischenhalten. **Tour prüfen** berechnet den direkten Straßenweg vom Ziel zurück zum gewählten Start. Ist das Ziel schon der Start, kommt keine weitere Strecke hinzu. Die Anfahrt zu einem selbst gewählten Start, Nachladen und Nachtanken sind nicht enthalten. Die Prüfung ändert die Navigation nicht.

* Bei **Reichweite** gibst du die verfügbaren Kilometer und die gewünschte Reserve ein. Ist ein aktueller Fahrzeugwert vorhanden, prüfe den Vorschlag. Die App zieht die Straßenkilometer beider Richtungen ab. Die vom Fahrzeug geschätzte Reichweite kann sich bei einer anderen Fahrweise ändern.
* Bei **Elektro**, **Benzin** oder **Diesel** gibst du Vorrat, Reserve, nutzbare Kapazität, Masse mit Ladung und Nebenverbrauch ein. Elektro rechnet in kWh, die beiden anderen Modelle in Litern. Beim Wind gilt die Richtung, **aus** der er kommt, im Uhrzeigersinn ab Nord. 90° bedeutet Ostwind. Ohne Windangabe rechnet die App mit Windstille. Ohne Akkutemperatur zählt keine Rückgewinnung.
* Setze den Haken für den Betrieb bei Zwischenhalten nur, wenn die Nebenverbraucher oder der Motor während der geplanten Pausen weiterlaufen. Die Zeit am Endziel zählt nicht dazu.

Beachte den **niedrigsten Vorrat der Tour**. Ein Gefälle kurz vor der Rückkehr kann den Akkustand wieder erhöhen, obwohl die Energie vorher schon gefehlt hätte. Negative Werte beschreiben einen Fehlbetrag. Die Anzeige vergleicht den niedrigsten Stand aus drei Szenarien mit deiner Reserve. Das ist eine Schätzung. Wetterwechsel, unbekannte Wartezeiten und abweichende Fahrzeugwerte können das Ergebnis erheblich verändern.

#### Annahmen der Schätzung

Die App zerlegt die Strecke an den Zwischenhalten und ansonsten in Abschnitte von ungefähr 300 m. Die mittlere Geschwindigkeit ergibt sich aus der Fahrzeit der jeweiligen Strecke. Gerechnet wird mit Änderungen der Bewegungsenergie, Steigung, Rollwiderstand und relativem Fahrtwind. Der Wind ist in beiden Richtungen derselbe, seine Wirkung hängt von der Fahrtrichtung ab. Drei Szenarien verwenden 90, 100 und 110 % des berechneten Roll- und Luftwiderstands. Die Spanne beschreibt nur diese Änderungen.

Die folgenden Werte sind Modellannahmen für einen Pkw. Sie sind keine Messungen an deinem Fahrzeug.

| Größe | Annahme |
| --- | --- |
| Rollbeiwert, Luftwiderstandsfläche, Luftdichte | 0,011 · 0,65 m² · 1,225 kg/m³ |
| Elektroantrieb | 88 % Wirkungsgrad, 65 % Rückgewinnung bei höchstens 50 kW mechanischer Bremsleistung |
| Rückgewinnung | Bei mehr als 85 % Akkustand sinkt die Leistung bis null bei vollem Akku. Zwischen −10 und 15 °C steigt sie, zwischen 40 und 50 °C fällt sie. Für Bremsvorgänge gelten 2 m/s². |
| Benzin, Diesel | 8,8 bzw. 9,8 kWh/l mit 25 bzw. 30 % Antriebswirkungsgrad |
| Nebenverbrauch und Stand | Bei Verbrennern 20 % Wirkungsgrad für elektrische Verbraucher, bei laufendem Motor zusätzlich 0,7 l/h im Stand |

#### Daten und Grenzen

Für den Rückweg erhält der eingerichtete Online-Routendienst erst mit **Tour prüfen** Ziel und Start. Im Offline-Modus rechnet das Gerät. Fahrzeugwerte bleiben im geöffneten Formular. Nur bei aktivem **Geländehöhen abrufen** fragt PrioCar [Mapzen Terrain Tiles auf AWS](https://registry.opendata.aws/terrain-tiles/) ab. AWS erhält die IP-Adresse und grobe Kacheln der durchfahrenen Gebiete, keine Liste der Fahrtpunkte. Bis zu 24 Kacheln der Zoomstufe 10 werden gemeinsam für beide Richtungen geladen. Sind mehr nötig, bleibt das Profil unbekannt.

PrioCar glättet benachbarte Messwerte und verwendet lokale Höhenunterschiede. Der Höhenbezug kann je nach Quelle abweichen. Gelände und Fahrbahn können insbesondere bei Brücken oder Tunneln deutlich auseinanderliegen. Lücken, sehr kurze Abschnitte und unplausible Höhensprünge zählen als eben. Siehe die [regionalen Datenquellen und Lizenzen](https://github.com/tilezen/joerd/blob/master/docs/attribution.md), in Europa insbesondere Copernicus EU-DEM mit Förderung der Europäischen Union, und die [Hinweise zum Höhenmodell](map-layers.md).

### Ladepause prüfen

Wähle unter **Route ansehen** den Eintrag **Ladepause prüfen** und dann den Besuch. **Ladepunkte suchen** schickt ein gerundetes Suchgebiet an den Hamburger SensorThings-Dienst. Die Liste enthält bis zu 100 Anschlüsse im Umkreis von einem Kilometer. Prüfe den Steckertyp. Ein Anschluss gilt nur bei einer höchstens fünf Minuten alten Freimeldung als frei. Bei älteren oder fehlenden Meldungen lässt sich die Pause beispielhaft berechnen. Eine Belegung am Ankunftstag lässt sich daraus nicht ableiten.

1. Wähle **Tarif, Leistung und Wege prüfen**. Trage nutzbare Akkukapazität, erwarteten Stand bei Ankunft und Ladeziel ein. Prüfe die Leistung des Anschlusses, die bei der Akkutemperatur erreichbare Fahrzeugleistung und den tatsächlich verfügbaren Anteil bei geteilter Leistung. Wenn nichts geteilt wird, trage die volle verfügbare Anschlussleistung ein. Die Außentemperatur beschreibt die Luft.
2. Gib die geplante Pause sowie Warte- und Rüstzeit an. Preise sind optional. Übernimm sie für genau diesen Anschluss aus deinem aktuellen Tarif. Eine Blockiergebühr je angefangene Minute ab einer festen Anschlussdauer kannst du separat eintragen. Sind keine solchen Gebühren fällig, gib in beiden Feldern 0 ein. Andere Preisregeln, Parkgebühren und Rabatte bleiben offen.
3. **Wege berechnen** sendet die Fahrtpunkte mit Ladeort an den Routendienst. FOSSGIS erhält den Fußweg zwischen Ladeort und ursprünglichem Besuch in beiden Richtungen. Prüfe den markierten Zugang. Die Leistungs-, Weg- und Preisfilter vergleichen deine geprüften Angebote. Nach 15 Minuten musst du die Eingaben erneuern.
4. **Zum Laden dort parken** ersetzt nach deiner Wahl die Anfahrt zum Besuch durch die Fahrt zum Ladeort. Die ursprüngliche Adresse bleibt als Ziel des Fußwegs erhalten. Die übrigen Besuche behalten ihre Reihenfolge. Keine Reservierung oder Zahlung. Vor Ort gelten Beschilderung, Belegung und Vertrag.

Das Rechenbeispiel begrenzt die Leistung auf das Minimum aus Anschluss, Fahrzeug und verfügbarem Anteil. Der angenommene Wirkungsgrad beträgt 90 %. Ab 80 % Ladestand sinkt die Fahrzeugleistung im Modell linear auf 25 % des Ausgangswerts. Die Pause umfasst Warte- und Rüstzeit. Als Mehrzeit zählen zusätzliche Fahrzeit, beide Fußwege und die Zeit, die über die Pause hinausgeht. Die Blockierzeit beginnt beim Anschließen. Überprüfe den tatsächlichen Verlauf am Fahrzeug.

Daten aus [Elektro Ladestandorte Hamburg](https://suche.transparenz.hamburg.de/dataset/elektro-ladestandorte-hamburg40) der Freien und Hansestadt Hamburg unter [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0), ausgewählt und formatiert von PrioCar. Wege über [FOSSGIS und OSRM](https://routing.openstreetmap.de/about.html) mit [OpenStreetMap-Daten](https://www.openstreetmap.org/copyright).

### Parken am Ziel

Wähle in **Route ansehen** den Eintrag **Parken am Ziel**. Gib die Dauer ab Einfahrt inklusive beider Fußwege ein. Mit der Höhe einschließlich Dachbox schließt du zu niedrige Anlagen aus. **Nur bekannte Höhe** entfernt auch unbekannte Durchfahrtshöhen. Die Beschilderung vor Ort entscheidet.

**Parkhäuser suchen** lädt das Hamburger Anlagenverzeichnis ohne deinen Zielpunkt. In der Liste stehen die Standorte im Umkreis von vier Kilometern. Einfahrtshinweis, Öffnungszeiten und Preistext stammen aus dem Verzeichnis. Nur widerspruchsfreie Meldungen bis 15 Minuten Alter zählen als aktuelle Belegung. Nach mehreren manuellen Abrufen nennt die App bei mindestens vier verschiedenen Messungen den Anteil mit freien Plätzen aus den letzten zwei Stunden dieses Besuchs der Seite. Das ist keine Vorhersage. Ein freier Platz sagt nichts über Ladesäulen oder Sonderplätze aus.

Unter **Zugänge und Kosten prüfen** markierst du auf der Karte die tatsächliche Einfahrt und gegebenenfalls einen abweichenden Fußgängerausgang. Prüfe Höhe, Zugang und Öffnung selbst. Die Filter für Barrierefreiheit und Ladepunkte berücksichtigen nur deine Bestätigungen. Mit **Straßen und Wege prüfen** gehen die geänderten Fahrziele zum Routendienst und beide Fußwege zwischen Ausgang und Ziel zu FOSSGIS. Die App prüft die Öffnung für die geschätzte Einfahrt und die geplante Ausfahrt getrennt.

Die einfache Schätzung gilt für erkannte Halbstunden- oder Stundenpreise je begonnenem Block, gegebenenfalls bis zum Tagesmaximum. Bei Feiertagen, Tageswechsel, unklaren Texten oder Sonderregeln prüfe den Vertrag und gib bei Bedarf den bestätigten Gesamtpreis für diesen Besuch ein. **In die Auswahl aufnehmen** bringt dich mit dem Ergebnis zurück zur Liste. Erst **Einfahrt als Autoziel übernehmen** ändert das Ziel der Autofahrt. Die ursprüngliche Adresse bleibt erhalten.

Quelle der ausgewählten und formatierten Angaben ist die Freie und Hansestadt Hamburg, [Parkhäuser Hamburg](https://suche.transparenz.hamburg.de/dataset/parkhaeuser-hamburg17), [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0).

## Routen vergleichen

Wähle auf der Standardkarte **Routen vergleichen** in der Zielvorschau, im Planer oder während der Navigation unter **⋮**.

* Tippe auf eine **graue Linie**, wo die Wege auseinanderlaufen, oder unten auf die Fahrzeit. Die gewählte Strecke erscheint blau. Bei vielen Vorschlägen lässt sich die Zeile seitlich verschieben.
* Verschiebe oder vergrößere die Karte. **Gesamte Route** zeigt wieder alle Wege. Ziehe das untere Feld für Entfernungen, Straßen und gegebenenfalls [geschätzte Ampelstopps](route-options.md#was-zählt-als-erwarteter-stopp) nach oben.
* Erst die Starttaste, etwa **Route 2 starten**, ersetzt die laufende Navigation.

PrioCar kann die Abschnitte einzeln anfragen. Jede Alternative ändert einen Abschnitt und behält die Reihenfolge der Stopps. Manchmal gibt es nur einen Weg. Unter **Verkehr, Abfahrt & Kosten** siehst du die Zeitquelle, die geschätzte Ankunft und gegebenenfalls Verzögerungen, Tunnel, Energie- und Mautkosten. Für die [Verkehrsschätzung](route-options.md#ankunftszeit-am-ziel) zählt der Verlauf der gewählten Strecke.

<img src="screens/compare-routes.png" width="285" alt="Zwei Wege zum Hamburger Flughafen mit aktueller Verkehrslage und Kameramarkierungen">

Im Beispiel vom 23. Dezember 2026 liegt die längere Strecke über Barmbek bei 21 Minuten. Der Weg über Eppendorf dauert laut OSRM eine Minute weniger. Android-Emulator mit simuliertem Startpunkt, Verkehrsfarben nach Daten der Freien und Hansestadt Hamburg, BVM, bearbeitet · [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0).

## Unterwegs

Zeigt PrioCar eine Alternative mit Zeitgewinn, prüfe die Entfernung bis zum Abzweig und die zusätzlichen Kilometer. Tippe auf die Ersparnis, um die Alternative zu übernehmen. **Auf Route bleiben** verwirft den Vorschlag. Die offenen Stopps bleiben erhalten. Unter **Fahrt & Daten → Verkehr & Routes API → Umweg anbieten ab** stellst du die gewünschte Mindestersparnis ein. Die Voreinstellung beträgt fünf Minuten.

Bei mehreren eindeutigen GPS-Messungen abseits der Strecke kann PrioCar den Weg zu den noch offenen Stopps neu berechnen. Bei unsicherer Position wartet die App auf eine zuverlässige Ortung.

Unter **⋮ → Stopp hinzufügen** oder **Stopps bearbeiten** siehst du die offenen Ziele. **Nächsten Stopp überspringen** berechnet den Weg zu den übrigen Zielen neu. **In Google Maps starten** übergibt die [verbleibenden Ziele](navigation.md#in-google-maps-fahren) an Google.

**Routen aktualisieren** berechnet den Vergleich vom neuen Standort. Im Vergleich ab GPS ist das nötig, wenn du dich seit der Abfrage mehr als 35 m entfernt hast. Diese Prüfung betrifft die Aktualität des Vergleichs. Sie begrenzt weder den Abstand zwischen GPS und Straße noch die Wahl eines eigenen Starts. Bei laufender Navigation bleibt der Vorschlag wählbar, solange du höchstens 15 m vom neuen Verlauf entfernt bist. PrioCar prüft die ersten 2 km, höchstens bis zum ersten offenen Stopp.

Mit [Zielverlauf](../README.md#ziele-speichern-und-wiederfinden) merkt sich PrioCar bei einer Unterbrechung Ziel und offene Stopps ohne Zeitlimit auf dem Gerät. Beim Fortsetzen berechnet die App den Weg vom aktuellen Standort aus.

## Android Auto

[PrioCar Navi](android-auto.md#im-stand-einrichten-und-losfahren) übernimmt die am Handy gestartete Standardroute mit ihren Stopps. Öffne im Auto **Routen vergleichen** nach der Zielwahl oder während der Navigation unter **Routen**. Die Liste zeigt bis zu drei Vorschläge mit Strecke und gegebenenfalls Fahrzeit und Straßennamen. **Ein Tipp startet den gewählten Weg direkt.** Mit Zurück bleibt die bisherige Strecke aktiv. Die Reihenfolge der Stopps änderst du am Handy.

## Kameras entlang der Route

Bei aktiver Kameraquelle zeigen Vorschau und [Routenübersicht](navigation.md#zoom-und-routenübersicht) bekannte Standorte bis **350 m beiderseits** der angezeigten Wege. Dazu gehören Nebenstraßen und die Gegenrichtung. Die nächste Warnung prüft die App getrennt anhand von Strecke oder Fahrtrichtung.

Die [Offline-Quelle](../README.md#kameras) enthält feste Kameras. Beim Direktabruf aktualisiert PrioCar die Daten am tatsächlichen Standort. Die Auswahl entlang der Strecke erfolgt auf dem Gerät. Beim Rückwärtsfahren, bei fehlender Ortung und in der Beispielfahrt pausiert der Direktabruf. In der Vorschau verschwinden dann die Punkte aus dieser Quelle. Mobile Punkte verfallen zehn Minuten nach dem letzten erfolgreichen Mobilabruf. Gibt es dort auch eine feste Kamera, bleibt diese sichtbar. Die Abdeckung kann lückenhaft sein. [Hinweise zur Nutzung in Deutschland](../README.md#kameras)

## Tempolimits

Das rot umrandete Schild zeigt bei freier Fahrt und während der Navigation das bekannte Limit in **km/h** auf dem Handy und in PrioCar Navi. In der Routenübersicht und auf der Medienkarte entfällt es. Ein niedrigeres Limit begrenzt die [Temposchätzung für Ampeln](forecast.md). Schilder vor Ort haben Vorrang.

* Für die [Zuordnung zur Straße](../lib/drive/road_limits.dart) gleicht PrioCar die GPS-Position auf dem Gerät mit OpenStreetMap ab. Die gemeldete Unsicherheit darf höchstens 16 m betragen. Wenn vorhanden, fließt auch die Fahrtrichtung ein. Bei unklarer Zuordnung oder erkannten bedingten Limits entfällt das Schild. Baustellen und wechselnde Beschränkungen können in den Daten fehlen.
* Unter **Fahrt & Daten → Grafik & GPS → Tempolimits** kannst du den anfangs aktiven Abruf abschalten. Valhalla bei FOSSGIS erhält auf **0,001°** gerundete Punkte der Umgebung und gegebenenfalls vorausliegender Straßen. Daraus lassen sich Standort und Richtung abschätzen. Diese Abfrage enthält weder gemessenes Tempo noch Zielnamen. Die Daten bleiben bis zu 15 Minuten im Arbeitsspeicher. Offline entfallen neue Abfragen.
* Das **eigene Tempo** stammt bevorzugt aus einer aktuellen, ausreichend genauen GPS-Messung, ersatzweise aus einer frischen [Fahrzeugmessung](vehicle-inputs.md#tempoquelle). Ohne Messung bleibt es unbekannt.

### Ankunft an der Tür

Öffne **Ankunft an der Tür** bei einer aufgenommenen Anlage. Der Fahrtbeginn ist der Zeitpunkt der Wegprüfung. Fahrzeit und frühere Pausen bringen dich zur Einfahrt. Trage die Suche und den Weg bis zum Ausgang in Minuten ein. Berücksichtige Zugänge zwischen Karte und Gebäude. Der Fußweg ab Ausgang führt zum ursprünglichen Ziel, auch wenn es im Innenhof liegt. Gib zusätzlich alle Verzögerungen eines vollen Tages zusammen ein. Vergleiche die Spanne mit deiner Terminzeit und plane den Rückweg ein.

Unter **Früheren Besuch bestätigen** kannst du für denselben Weg die tatsächliche Einfahrt in Hamburger Ortszeit und die drei Dauern eintragen. Das Gerät behält bis zu 160 bestätigte Besuche. Es speichert Anlagenkennung, Wochentag, Sechsstundenblock, Weglängenklasse in 250-Meter-Schritten und die drei Zeiten. **Türzeiten löschen** entfernt alle Einträge. Das Modell gewichtet ganze Besuche anhand von Weglänge, Anlage und Zeit. Einzelne Meldungen verändern die Mitte zunächst wenig. Die Spanne umfasst beide eigenen Szenarien und die gewichteten 10- und 90-Prozent-Werte der Gesamtdauern. Sie ist keine pünktliche Ankunftsgarantie.

### Parkscheinautomaten

Öffne **Parken am Ziel**, trage die Dauer ein und tippe auf **Parkscheinautomaten → Automaten suchen**. Ein gerundetes Suchgebiet geht an Hamburg. Die App zeigt aktive Geräte bis 750 m vom Ziel. Filtere nach Straße oder Nummer. Prüfe Standort, Straßenseite, Schilder, Bewohnerregeln und Höchstdauer. Benachbarte Geräte derselben Straße können unterschiedliche Angaben haben. Der Automat zeigt keine Belegung. Markiere den tatsächlichen Stellplatz und prüfe beide Fußwege.

Die Minutenschätzung verwendet nur die Überschneidung mit den Gebührenzeiten und berücksichtigt den Mindestbetrag. Überschneidungen zählen einmal. Bestätige fehlende Tageszeiten nur bei ausdrücklich gebührenfreien Tagen. Feiertagsregeln, Sondertarife und Abrechnungstakt am Schild prüfen. Bei unklaren Angaben kannst du den bestätigten Gesamtpreis eintragen. Zu lange Besuche lassen sich nicht übernehmen.

**Erinnerung zum Rückweg** öffnet die Android-Uhr. Gib die tatsächliche Restzeit auf dem Ticket in abgerundeten Minuten und einen Puffer ein. Gehzeit und Puffer werden abgezogen. Nur die verbleibenden Sekunden und „Rückweg zum Auto“ gehen an die Uhr. Kontrolliere dort Start, Dauer und Ton. Bei fehlender Uhr oder knapper Zeit selbst handeln. Die App löst keine Zahlung aus.

Quelle der ausgewählten und formatierten Angaben ist die Freie und Hansestadt Hamburg, [Parkscheinautomaten Hamburg](https://suche.transparenz.hamburg.de/dataset/parkscheinautomaten-hamburg13), [Datenlizenz Deutschland – Namensnennung – Version 2.0](https://www.govdata.de/dl-de/by-2-0).

### Parkplätze vergleichen

Öffne **Parken am Ziel**. Wähle eine einheitliche Parkdauer. Prüfe mindestens zwei Orte über **Parkhäuser suchen**, **Parkscheinautomaten** oder **P+R suchen** und nimm sie in die Auswahl auf. Eine erneute Anlagensuche ersetzt die Auswahl derselben Art. Ändern sich Dauer oder Fahrzeughöhe, prüfe alle Orte erneut. Die Freimeldung gilt nur zum Messzeitpunkt. Bei P+R gilt die [Tageskarte](https://www.pr.hamburg/preise/tageskarten/) für die Weiterfahrt im HVV und höchstens 24 Stunden. Markiere am P+R-Platz auch die Haltestelle für die Fußwege. Die Kosten der Bahn kommen zur Parkgebühr hinzu.

**Parkplätze vergleichen** rechnet ab einer gemeinsamen Abfahrt. Prüfe Öffnung und eigene Preisangaben für diesen Zeitpunkt. Gib den Termin in Minuten, die gesamten Fahrtkosten mit dem Auto sowie Suche und Ausstieg an. Bei P+R zählen die vollständigen Wege einschließlich Zugang, Umstieg und Wartezeit für beide Richtungen. Nur bei vorhandener Fahrkarte dürfen deren Zusatzkosten null sein. Achte auf die Zeit, die vor der Rückfahrt für den Besuch bleibt.

Trage je Ort gemeinsam auftretende Zusatzminuten und ihre angenommene Wahrscheinlichkeit ein. Die App berechnet aus beiden Szenarien die mittlere Ankunft, die Terminchance und die erwartete Verspätung. Ohne Gewichtung zeigt sie günstige, schnelle und zuverlässige Möglichkeiten getrennt. Unbekannte Preise bleiben offen. Der freiwillige Zeitwert gilt für Anreise und Rückweg bis zum Auto. Der Verspätungszuschlag gilt nur für die zu spät verbrachten Minuten. Bei zwei vergleichbaren Preisen zeigt die App, ab welchem Zeitwert sich der teurere Weg rechnet.

Quelle der ausgewählten und formatierten Angaben ist die Freie und Hansestadt Hamburg, [Park+Ride-Anlagen Hamburg](https://suche.transparenz.hamburg.de/dataset/park-ride-anlagen-hamburg32), [Datenlizenz Deutschland – Namensnennung – Version 2.0](https://www.govdata.de/dl-de/by-2-0).

### Weiter mit StadtRAD

Wähle bei einem aufgenommenen Parkhaus oder Straßenplatz **Weiter mit StadtRAD → Stationen und Räder abrufen**. Für die Verfügbarkeit geht ein gerundetes Suchgebiet am Ausgang an Hamburg. Die App verknüpft Meldungen bis fünf Minuten mit einer eindeutig zugeordneten Station innerhalb von 20 Metern. Bei fehlender oder doppelter Zuordnung bleibt der Bestand unklar. Eine heutige Freimeldung ist keine Reservierung.

Wähle eine Ausleihe und eine andere Rückgabestation bis jeweils einen Kilometer von Ausgang und Tür. Prüfe die [Rückgaberegeln](https://stadtrad.hamburg.de/de/fragen-und-antworten) beim Anbieter. Lastenpedelecs sind an die Heimatstation gebunden. Die Einwegfahrt gilt für normale Räder. Berücksichtige Wetter, Betriebszeiten, Rückgabe und die Chance auf ein Rad bei deiner Ankunft. Gib den bestätigten Preis ein, bei abgedeckter Fahrt null Euro. FOSSGIS erhält die Wegepunkte für Fußwege und Radfahrt. Der Ersatzweg enthält den Umweg zur Ausleihe und die Wartezeit. Für die Rückkehr zum Auto bleibt der geroutete Fußweg sichtbar.

Quelle der ausgewählten und formatierten Angaben ist die Freie und Hansestadt Hamburg, [StadtRAD-Stationen Hamburg und SensorThings](https://suche.transparenz.hamburg.de/dataset/stadtrad-stationen-hamburg39), [Datenlizenz Deutschland – Namensnennung – Version 2.0](https://www.govdata.de/dl-de/by-2-0).

### Luft am Fußweg

Tippe bei einem geprüften Ort auf **Luft am Fußweg prüfen**. Bei P+R gilt die Anzeige für den Zugang zur Haltestelle. Hamburg erhält keine Wegpunkte. Die App sucht lokal die drei nächsten Messstationen bis fünf Kilometer vom Weg und zeigt Stationstyp, kürzesten Abstand zum Weg, Hamburger Messzeit und Alter. Fehlende Werte und Messungen über zwei Stunden bleiben ohne aktuellen Index.

Der [Luftqualitätsindex](https://hamburg.luftmessnetz.de/lqi) beschreibt stündliche Stufen von 1 bis 5. Er lässt sich weder in eine persönliche Dosis umrechnen noch über Wegminuten aufsummieren. Bei dieser Stationsdichte ist keine Empfehlung für einzelne Seitenstraßen möglich.

Quelle der ausgewählten und formatierten Angaben ist die Freie und Hansestadt Hamburg, [Hamburger Luftmessnetz](https://suche.transparenz.hamburg.de/dataset/hamburger-luftmessnetz-halm29), [Datenlizenz Deutschland – Namensnennung – Version 2.0](https://www.govdata.de/dl-de/by-2-0).

### P+R mit Anschluss

Wähle bei einer geprüften P+R-Anlage **P+R mit Anschluss** und **Regionalfahrplan laden**. Für den Hamburger Ausschnitt des [Schienenregionalverkehrs](https://gtfs.de/de/feeds/de_rv/) stehen Direktfahrten und ein selbst gewählter Umstieg in beiden Richtungen zur Verfügung. Wähle den zur Markierung passenden Einstieg bis 250 m und einen Zielhalt bis 5 km von der Tür. FOSSGIS erhält die Punkte für beide Fußwege. Der Bahnsteigpuffer muss die Wege vom markierten Einstieg und am Zielhalt abdecken. Prüfe Gleise, Mindestumsteigezeit, Ausfälle, Aufzüge, Ersatzverkehr und die letzte Rückfahrt in der [HVV-Auskunft](https://www.hvv.de/de/fahrplaene/fahrplanauskunft). Eine Umsteigezeit von 3 bis 60 Minuten muss in beiden Richtungen genügen. Für eine notwendige stufenfreie Verbindung verwende eigene geprüfte Fahrten.

Die App lädt auf Wunsch den Regionalfahrplan und bei der Prüfung [Echtzeitmeldungen](https://gtfs.de/de/realtime/), jeweils höchstens 16 MiB. GTFS.de erhält keine Suchpunkte. Der lokale Fahrplanindex bleibt bis vier Stunden im Arbeitsspeicher. Geprüft werden Parkzeiten bis 24 Stunden, Fahrten des passenden Betriebstags einschließlich der Ausnahmen und Fahrten nach Mitternacht. Der Ausschnitt reicht von 53,40 bis 53,68 Grad Nord und 9,75 bis 10,25 Grad Ost. Er umfasst nur ausgewiesene Regional- und S-Bahn-Verbindungen. Einzelne Meldungen ersetzen Planzeiten nur bei eindeutiger Zuordnung. Ausfälle und ausgelassene Halte entfallen. Bei einer verspäteten Abfahrt ohne neue Ankunft verschiebt sich die geschätzte Ankunft entsprechend. **Plan** bedeutet fehlende aktuelle Meldung. Ein vollständiger Betrieb ist damit nicht bestätigt.

Quellen für die örtliche Fahrplanauswahl und den Zeitabgleich sind GTFS.de auf Basis von DELFI e.V. unter [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) und GTFS.de Echtzeit unter [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Die abgeglichenen Echtzeitangaben stehen ebenfalls unter CC BY-SA 4.0.

Alternativ markiere die Zielhaltestelle und trage passende Gesamtverbindungen von Hand ein. Gib pro Zeile Abfahrt, Ankunft, Anzahl der Umstiege und Linie an. Die Beispielzeile `23:47 24:10 0 S1` bedeutet Ankunft am nächsten Tag um 00:10 Uhr. Die Hamburger Uhrzeit bezieht sich auf das angezeigte Datum. Gib Suchzeit, Puffer, Aufenthaltsdauer, mögliche Verzögerung, deren Wahrscheinlichkeit und die Kosten ein. Bei vorhandener Fahrkarte kannst du null Euro angeben.

**Anschlüsse prüfen** zeigt für deine Szenarien die Chance auf den ersten Zug und die nächste passende Verbindung bei Verzögerung. Es zählen nur Wege mit Rückkehr innerhalb der Parkdauer. In der Auswahl bleiben Verbindungen, die bei Ankunft, Preis, Wegen und Umstiegen keine andere vollständig übertrifft. Die tatsächliche Auslastung und die letzte Rückfahrt vor Reisebeginn erneut prüfen.

### Fahrzeugdiagnose

Öffne im Stand **Fahrzeugdaten → Fahrzeugdaten prüfen**. Verbinde für die zusätzlichen Kanäle Android Auto. Bestätige den Stillstand. **Kilometerstand beim Host anfragen** ist freiwillig. Eine Freigabe erscheint erst, wenn Android sie tatsächlich meldet. Der [Car Hardware API](https://developer.android.com/training/cars/apps/library/car-hardware-api) fehlen je nach Host einzelne Funktionen. Android Automotive und vorhandene separate Empfänger stehen als eigene Quellen in der Übersicht.

**60 Sekunden messen** prüft GPS, Beschleunigung, Drehrate, Licht und Luftdruck am Telefon sowie erreichbare Android-Auto-Kanäle. Der Test endet selbstständig, beim Verlassen der Seite oder bei Trennung der Telefonansicht. Die App speichert keine Standortspur. **Messung löschen** verwirft den Bericht im Arbeitsspeicher. Bediene das Telefon nur im Stand.

Die typische Rate folgt aus dem mittleren Abstand im Sinn des Medians. P95 gibt den Wert an, den mindestens 95 Prozent der Stichprobe nicht überschreiten. Latenz misst den Abstand zwischen Messung und Empfang auf derselben monotonen Uhr. Doppelte und ältere Zeitstempel werden aussortiert. Alter und Pausen über zwei Sekunden dienen als Hinweis. Bei unveränderten Daten kann eine Quelle lange schweigen. Ein fehlender Wert beweist keinen Sensorausfall.

### Fahrzeugprofile

Öffne im Stand vor Fahrtbeginn **Fahrzeug → Fahrzeugprofile** über das Profilsymbol. **Modell von Android Auto prüfen** fragt beim verbundenen Host nur Hersteller, Modell und Baujahr ab. Der Vorschlag verwendet verfügbare Merkmale. Hersteller und Modell zählen als gemeinsame Modellangabe. Widersprüche schließen einen Vorschlag aus. Bei zwei gleichen Fahrzeugen, einem Mietwagen oder fehlenden Daten wählst du selbst. Ein Modellvorschlag wechselt kein Profil.

Mit **Neues Profil** speicherst du unter einem Kurznamen Gesamthöhe inklusive Aufbau, Antrieb, Reserve, Stecker, Verbrauch bei 50 und 120 km/h sowie die bevorzugte Darstellung. Prüfe eigene Werte in Litern oder bei Elektroautos in kWh. Die Verbrauchsangaben sind persönliche Referenzpunkte. Die Reichweitenrechnung behält ihre separat zu prüfenden Eingaben. **Auswählen** aktiviert nach Bestätigung die Darstellung. **Parken am Ziel → Höhe aus Profil prüfen** übernimmt ausschließlich die bestätigte Höhe. Aus dem 3D-Modell lässt sich keine reale Höhe ableiten.

Eine Änderung am Dachaufbau erfordert eine neue Bestätigung. **Ohne Profil fahren** hebt die Zuordnung auf. Du kannst einzelne Einträge löschen. Die Kartendarstellung bleibt separat erhalten. Die App speichert höchstens 24 Profile auf diesem Gerät und fragt weder Kennzeichen noch Fahrgestellnummer ab.

### Kilometer vergleichen

Öffne vor der Fahrt **Fahrzeugdaten → Fahrzeugdaten prüfen**. Bei verbundenem Android Auto kannst du im Stand den Kilometerstand anfragen und nach tatsächlicher Freigabe den **Kilometervergleich einschalten**. Die Erfassung endet beim Ausschalten oder beim Trennen der Projektion. Ein Host kann trotz Freigabe schweigen. Beim [Android-Auto-Kilometerstand](https://developer.android.com/reference/androidx/car/app/hardware/info/Mileage) unterscheiden sich die Zählerschritte je Fahrzeug.

Im Rückblick unter **Fahrtdetails** findest du den beobachteten Anteil der Fahrzeit und den längsten durchgängigen Abschnitt mit mindestens zwei brauchbaren Zählerständen. Die App integriert die Geschwindigkeit im selben Zeitfenster und vergleicht bei durchgängiger Routenführung die Kartenstrecke. Sie schneidet die Teilintervalle an den Messzeiten ab. Bei Messlücken, erkanntem Rückwärtsgang oder einem Zählerwechsel beginnt ein neuer Abschnitt.

Der Vergleich nimmt einen möglichen Zählerschritt von einem Kilometer an. Für kurze Strecken bleibt das Ergebnis offen. Die Rundungsgrenze gilt unter dieser Annahme. Der Rückblick speichert nur Summen, Zeitanteile und Zählwerte für Unterbrechungen. Beim Löschen des Rückblicks verschwinden auch diese Angaben.

### Positionsvergleich

Öffne im Stand **Fahrzeugdaten prüfen**. Bei freigegebenem genauem Standort und verbundenem Android Auto können zusätzlich zu GPS auch Fahrzeugpositionen eintreffen. Trage den maximalen horizontalen Abstand zwischen Telefon und Fahrzeugantenne nur ein, wenn er bekannt ist. Ohne diese Angabe bleiben die Positionen getrennt. Starte die freiwillige 60-Sekunden-Messung.

Die Diagnose zeigt Alter und horizontale Genauigkeit je Quelle zum Messzeitpunkt. Meldungen über zwei Sekunden und Paare mit mehr als einer halben Sekunde Zeitversatz werden nicht kombiniert. Bei einem Ausfall bleibt die jeweils andere Quelle sichtbar. Ein Abstand unter einem halben Meter gilt vorsichtshalber als mögliche Doppelmeldung. Größere Widersprüche bleiben getrennt. Bei passenden Messungen zeigt die App einen konservativen Vergleich mit gleich gewichteter Kovarianzschnittmethode. Sie berücksichtigt die Unsicherheit aus Antennenabstand und möglicher Bewegung zwischen den Zeitstempeln. Gleiche Genauigkeiten halbieren die Unsicherheit nicht.

Das Verfahren vergleicht nur die horizontale Ebene. Die Höhenbezüge können verschieden sein. Für den Bericht verlassen nur Abstände, Unsicherheiten und Zählwerte das Messfenster. Die App speichert keine Standortspur und ändert weder Straßenzuordnung noch Zielführung.

### Beifahrer

Bei aktiver Zielführung mit Android Auto öffnet die mitfahrende Person auf dem Telefon im Routenmenü **Beifahrer · Stopp vorschlagen**. Lass das Telefon am Steuer liegen. Suche einen Ort oder markiere ihn auf der Karte. Wähle den nächsten Halt nach dem neuen Stopp und gib für den Aufenthalt eine Mindest- und eine Höchstdauer ein. **Beide Routen prüfen** ruft zwei Wege vom gleichen Ausgangspunkt ab. Die bisherigen Stopps behalten ihre Reihenfolge.

Ziehe die Details auf der Vorschaukarte hoch. Die Zeitspanne beruht auf den eingegebenen Aufenthaltszeiten und den Fahrzeiten des Routendienstes. Ein zusätzlicher Live-Verkehrsabruf erfolgt hier nicht. Bei einer direkt aus der Planung gestarteten Fahrt berücksichtigt die Vorschau die hinterlegten Pausen, Park- und Gehzeit, den Zieltermin und den Zeitpuffer. Der längere Aufenthalt muss in den Termin passen. Die Reichweitenreserve ist eine Differenz zur ganzen neuen Strecke. Laden oder Tanken bitte gesondert prüfen.

Die Karte am Telefon lässt sich unabhängig bewegen. Erst **Vorschlag übernehmen** ändert die gemeinsame Route. Zurück oder **Vorschlag ablehnen** lässt sie unverändert. Bei größerer Bewegung oder nach zwei Minuten erneut berechnen und den aktualisierten Vorschlag prüfen. Nach einem Verbindungsabbruch, einem erreichten Halt, einer anderen Routenwahl oder einem neueren Vorschlag die aktuelle Fahrt neu laden. Die Autoansicht behält ihre normalen Bedienelemente.

### Parkdeck und Rückweg

Öffne in der leeren Suche **Parkdeck und Rückweg**. Im Stand kannst du den aktuellen Punkt vormerken oder einen Punkt auf der Karte wählen. Gib die Beschilderung und eine Notiz ein, z. B. die Säulennummer. **Punkt und Notiz speichern** ersetzt den letzten Parkplatz im lokalen Verlauf. Wenn der Verlauf pausiert, ist das Speichern ausgeschaltet.

Für die freiwillige Messung montiere das Telefon flach und fest mit der Oberkante in Fahrtrichtung. Vor der Einfahrt im Stand auf ebener Fläche die bekannte Ebenenhöhe in Metern eingeben. Bei verschiedenen Höhen die Abstände ab Einfahrt in Fahrtreihenfolge mit Leerzeichen trennen. **An der Einfahrt messen** hält die Außenposition, ihre Genauigkeit und den Zeitpunkt fest. Warte im Stand auf die Referenz. Lass das Telefon während der Fahrt liegen. Die Messung endet im Stillstand nach Bewegung, beim Verlassen der Seite, bei einer Unterbrechung oder nach spätestens drei Minuten. Bestätige erst nach dem Parken die Beschilderung und speichere den Punkt. Die Einfahrt bleibt in diesem Fall der Rückkehrpunkt.

Die Messung verwendet Luftdruck, Längsneigung, Drehrate und das verfügbare Tempo aus der App. Die Einfahrt ist Ebene null. Nur eine passende Kurvenfahrt mit Steigung und Druckänderung liefert einen Hinweis auf eine oder zwei mögliche Ebenen. Gerade Rampen, eine Brückeneinfahrt, ein offenes Fenster, fehlende Geschwindigkeit, ein Zwischenhalt oder ein bewegtes Telefon können die Schätzung verhindern oder verfälschen. Ein Aufzug oder Schritte nach dem Parken sollen nicht mitgemessen werden. Die App speichert keine Bewegungsreihe. Eine bestätigte Bezeichnung lässt sich ausdrücklich für spätere Besuche an derselben Einfahrt und relativen Ebene merken. Nur die letzte solche Zuordnung bleibt auch nach Abfahrt erhalten.

Öffne zum Wiederfinden dieselbe Seite. Richte das Telefon nach Norden aus. Die Anzeige berechnet Richtung und Luftlinie vom aktuellen Ort zum gespeicherten Punkt lokal. Sie zeigt keinen begehbaren Weg im Gebäude. Prüfe Beschilderung, Treppen und Aufzüge. Bei unsicherem Empfang helfen die letzte Genauigkeit und die Notiz. **Parkplatz und Ebenenbezeichnung löschen**, das Löschen des Verlaufs oder das Pausieren des Verlaufs entfernt die gespeicherten Angaben.

### Luft am Zielweg

Öffne in der Routenvorschau **Luft am Zielweg** und markiere den Beginn eines Fußwegs bis fünf Kilometer vor der Tür. **Fußweg und Luft prüfen** sendet beide Punkte für den Fußweg an FOSSGIS. Die App ruft den bundesweiten Stationskatalog und drei Messstunden ohne Wegpunkte beim [Umweltbundesamt](https://luftdaten.umweltbundesamt.de/api/air-data/v4/doc) ab und sucht lokal die drei nächsten Stationen bis fünf Kilometer vom Weg.

Die Zeitangaben im JSON-Dienst der Version 4 beziehen sich auch im Sommer auf MEZ. Angezeigt wird die deutsche Ortszeit am Messende. Indexstufen reichen von sehr gut bis sehr schlecht. Messungen über zwei Stunden sind als veraltet markiert. Unvollständige Reihen und fehlende Messungen bleiben sichtbar. Die Station beschreibt das Umfeld. Aus dem Index lässt sich keine persönliche Dosis oder Empfehlung für einzelne Seitenstraßen ableiten.

Quelle ist das Umweltbundesamt mit den Messnetzen der Länder und des Bundes, [Datenlizenz Deutschland – Namensnennung 2.0](https://www.govdata.de/dl-de/by-2-0). Geändert wurden die örtliche Auswahl und die Zeitdarstellung.

### Einfahrtszeit aus Parkdeck

Öffne **Ankunft an der Tür** und **Früheren Besuch bestätigen**. **Zeit aus Parkdeck prüfen** ist verfügbar, wenn eine als Einfahrt vorgemerkte Position höchstens 75 m von diesem Eingang entfernt ist, eine gemeldete Genauigkeit bis 35 m hat und höchstens sieben Tage zurückliegt. Prüfe, ob es dieselbe Anlage war, und bestätige Datum und tatsächliche Einfahrtszeit. Erst **Abgeschlossenen Besuch speichern** übernimmt die eigenen Zeitangaben in die getrennte Türstatistik. Position, Ebenenbezeichnung und Notiz verbleiben im Parkplatzspeicher.

### Bahnfahrten im Parkplatzvergleich

Wähle nach **Anschlüsse prüfen** die Schaltfläche **Fahrplan für Parkplatzvergleich merken**. Die Auswahl bleibt nur bei dieser geprüften Anlage im geöffneten Planer erhalten. Im Vergleich zählen die eingegebenen Fahrt- und Ticketkosten, Aufenthaltsdauer, Zugänge, Risikowerte und die verfügbaren Hin- und Rückfahrten. **Eigene Bahnzeiten verwenden** wechselt zur manuellen Eingabe.

Bei **Auswahl bewerten** prüft die App den Fahrplan für die gemeinsame Abfahrt neu. Es zählt die früheste erreichbare Ankunft mit einer zulässigen Rückfahrt innerhalb der zuvor geprüften Parkzeit. Im Verzögerungsszenario können sich beide Züge ändern. Die Zeitkosten gewichten auch die unterschiedlichen Rückwege. Fehlt eine passende Rückfahrt oder ist die Meldung zu alt, prüfe P+R erneut. Bei einer erneuten Prüfung können auch spätere Verbindungen berücksichtigt werden, die beim ersten Abruf außerhalb der Parkzeit lagen.
