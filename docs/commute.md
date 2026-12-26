# Nach Hause und zur Arbeit

## Abfahrt prüfen

Tippe neben **Zuhause** oder **Arbeit** auf die Uhr. Der [Zeitvergleich](planner.md#abfahrt-planen) berechnet die Ankunft bei Abfahrt jetzt sowie 15 und 30 Minuten später. Eine bevorzugte Einfahrt wird berücksichtigt. Für einen Termin wähle **Ankunft festlegen**, ergänze Parken, Fußweg und Puffer und tippe auf **Abfahrten vergleichen**. Die Uhr öffnet die Planung, der Kurzbefehl auf dem Startbildschirm startet die Fahrt.

## Kurzbefehle einrichten

<img src="screens/commute-setup.png" width="32%" alt="Auswahl der Standardroute oder einer Google-Navigation für den Kurzbefehl Zur Arbeit"> <img src="screens/commute-route.png" width="32%" alt="Gestartete Route zur Arbeit mit Abbiegehinweis und Ankunftszeit">

Die Aufnahmen zeigen PrioCar 2.8.0 vom 22. Dezember 2026 im Android-16-Emulator. Rechts siehst du die per Kurzbefehl gestartete Standardroute. Die Position und der Arbeitsort sind Beispiele in Hamburg. Kartendaten von [OpenFreeMap](https://openfreemap.org/), [© OpenMapTiles](https://openmaptiles.org/) und [© OpenStreetMap-Mitwirkenden](https://www.openstreetmap.org/copyright).

1. Öffne **Fahrt & Daten** über das Reglersymbol in der Suchleiste. Tippe auf **Kurzbefehle** und wähle **Nach Hause** oder **Zur Arbeit**. Ist noch keine Adresse hinterlegt, suche sie und speichere sie als **Zuhause** oder **Arbeit**.
2. Prüfe den Zielpunkt. Wähle **Standardroute** oder **Externe Google-Maps-App** und tippe auf **Speichern**.
3. Tippe auf **Zum Startbildschirm hinzufügen** und bestätige im Android-Launcher. Auf unterstützten Geräten kannst du auch das PrioCar-Symbol gedrückt halten und den Kurzbefehl auf den Startbildschirm ziehen.

Ein Tipp auf den Kurzbefehl öffnet PrioCar und startet den gewählten Weg. Ist eine andere Navigation aktiv, beende sie zuerst. Beim ersten Aufruf eines noch nicht eingerichteten Kurzbefehls fragt PrioCar nach Ziel und Anbieter. Fehlendes GPS kann den automatischen Start verhindern. Für frühere Kurzbefehle der eingebetteten Google-Navigation wählst du den Anbieter erneut. Die App wechselt dann nicht eigenständig zu einem anderen Anbieter. Bleibt die Zielvorschau nach dem Antippen offen, prüfe die Position und tippe bei der Standardroute auf **Route starten**.

Online übermittelt die Standardroute Start und Ziel je nach [Routenoptionen](route-options.md) an OSRM oder Valhalla bei FOSSGIS. [Offline](offline.md) berechnet PrioCar die Strecke auf dem Gerät. Bei aktivierter [Routes API](navigation.md#verkehr-und-routes-api-einrichten) fragt PrioCar zusätzlich Google Maps nach dem Verkehr. Die externe Maps-App erhält die Zielkoordinaten und berechnet ihren eigenen Weg. Für die Standardroute und die Übergabe an Maps ist kein eigener Google-Schlüssel nötig.

## Fahrtanzeige vor Maps starten

Aktiviere **Fahrtanzeige vor Maps starten** beim Einrichten des externen Maps-Kurzbefehls. Für einen einzelnen Weg öffne in der Zielvorschau den Pfeil neben **In Google Maps starten**. Er erscheint außerhalb des Hamburg-Beispiels, solange die Fahrtanzeige aus ist. Schalte die Option ein und tippe auf **In Google Maps starten**.

Erlaube den genauen Standort und Benachrichtigungen. PrioCar wartet vor der Übergabe auf die [Fahrtanzeige](android-auto.md#auf-dem-handy-ohne-android-auto). Scheitert der Start, kannst du abbrechen oder **Ohne Anzeige fortfahren** wählen.

Die Fahrtanzeige aktiviert GPS im Hintergrund. Live-Werte und eingeschaltete Kamerahinweise können auf dem Sperrbildschirm stehen. Die Medienkarte startet dabei nicht. Tippe in der Benachrichtigung auf **Beenden**, wenn du die Anzeige nicht mehr brauchst. Die externe Maps-App meldet PrioCar weder ihren Streckenverlauf noch die Ankunft.

## Eine Einfahrt statt der Hausadresse wählen

1. Öffne das Lesezeichen neben dem Ort, etwa unter **Ziel suchen → Gespeicherte Orte**.
2. Öffne **Einfahrt merken**. Wähle **Auf Karte markieren**. Verschiebe die Karte, bis die Spitze der Markierung genau auf der Einfahrt liegt. Tippe auf **Punkt übernehmen**. Bist du bereits dort, kannst du mit aktueller GPS-Position **Aktuellen Standort übernehmen** wählen.
3. Mit **Als Standard verwenden** fahren die Kurzbefehle und gespeicherte Ziele in PrioCar Navi direkt zur Einfahrt. Tippe auf **Speichern**. Bei einer manuellen Auswahl auf dem Handy kannst du in der Vorschau zwischen **Adresse** und **Einfahrt** wechseln. Auf der Karte siehst du die jeweils ausgewählte Position.
4. Zum Löschen öffne wieder das Lesezeichen und wähle **Einfahrt → Einfahrt entfernen → Speichern**. Bei der nächsten Auswahl gilt die Adresse. Eine bereits gestartete Route bleibt bestehen.

## Nach einem Umzug

Speichere die neue Adresse als **Zuhause** oder **Arbeit**. Die bisherige Adresse bleibt ein Favorit, die zugehörige Einfahrt wird entfernt. Die nächste Verwendung des Kurzbefehls verlangt eine Bestätigung, auch wenn du die Standardposition zwischen Adresse und Einfahrt wechselst. Bei einer gelöschten Zuordnung öffnet sich die Zielauswahl.

Die Kurzbefehle im Launcher enthalten nur die Zuordnung zu Zuhause oder Arbeit. PrioCar liest die Adresse jeweils auf dem Gerät nach. Die Einfahrt bleibt unabhängig vom zuletzt erkannten [Parkplatz](vehicle-inputs.md) gespeichert. Adresse und Einfahrt zählen im [Zielverlauf](../README.md#ziele-speichern-und-wiederfinden) als ein Ort. Ein Wechsel des Anbieters in derselben Zielvorschau erzeugt keinen zweiten Start.
