# Die zehn ursprünglichen Ideen in PrioCar

Die [zehn Fahrzeugfunktionen ab Version 2.18.0](vehicle-ideas.md) ergänzen die ursprünglichen Ideen.

Alle zehn Punkte der [ursprünglichen Ideenliste](https://github.com/nabil-2/priocar-app/blob/306cedf9f42c9046a0279a81b9a40e9b1118b867/docs/ideas.md) sind seit Version 2.8.0 enthalten. Zum Ausprobieren genügt die Standardkarte ohne API-Schlüssel. Der [Prüfbericht](checks.md#version-280) beschreibt die Tests und ihre Grenzen.

| Wann? | Funktion | Wo finde ich sie? |
|---|---|---|
| Vor der Abfahrt | [5 · Kurzbefehle](#5-mit-einem-tipp-in-den-arbeitsweg-starten) und [10 · Einfahrt](#10-die-richtige-einfahrt-merken) | Fahrt & Daten oder Lesezeichen am Ziel |
| Bei der Routenwahl | [7 · Ruhigere Route](#7-die-ruhigere-route-wählen) und [8 · Ankunft am Ziel](#8-ankunftszeit-am-ziel-mit-ampelwartezeiten) | Zielvorschau und laufende Standardroute |
| Vor der Ampel | [4 · Ankunft bei Grün](#4-reicht-mein-jetziges-tempo) und [1 · Grüne Welle](#1-grüne-welle) | Ampelfeld auf dem Handy, nächste Ampel auch im Auto |
| Im Stillstand | [6 · Stop-and-go](#6-stop-and-go-erkennen) und [2 · Ton bei Grün](#2-ton-beim-wechsel-auf-grün) | Automatische Erkennung und optionaler Ton |
| Nach dem Ankommen | [3 · Fahrtrückblick](#3-rückblick-nach-der-fahrt) und [9 · Lokales Lernen](#9-aus-früheren-fehlprognosen-lernen) | Fahrt & Daten |

## 1. Grüne Welle

Auf einer Standardroute prüft PrioCar bis zu drei aufeinanderfolgende Ampeln. Nur wenn ihre gepufferten Grünfenster zusammenpassen, zeigt das Handy einen [gemeinsamen Tempobereich](route-options.md#grüne-welle). Die Anzeige bleibt innerhalb des aktuellen Tempos und deiner Obergrenze. Beachte die Schilder vor Ort.

## 2. Ton beim Wechsel auf Grün

Aktiviere im Stand **Fahrt & Daten → Ton bei Grün**. Der [kurze Ton](arrival.md#optionaler-ton-bei-grün) setzt einen Halt bei Rot und einen frisch gemeldeten Grünbeginn an derselben Ampel voraus. Ein Countdown genügt dafür nicht. Bei einer verspäteten Meldung, in der Schlange oder im Hamburg-Beispiel bleibt es still. Prüfe immer die Ampel vor Ort.

## 3. Rückblick nach der Fahrt

**Fahrt & Daten → Fahrtrückblick** zeigt die gemessene Fahrzeit und den [Vergleich von Prognosen mit späteren Schaltungen](reports.md#ampeln-auswerten). Bei freier Fahrt wählst du am Ziel **Rückblick abschließen**. Fehlende Prognosen und fehlende Bestätigungen werden getrennt gezählt.

### Wie viel Zeit habe ich gespart?

Bei 25 Minuten Fahrt und einer Schätzung von 28 Minuten bist du drei Minuten früher angekommen als vorhergesagt. Ob du ohne Hinweise länger gebraucht hättest, lässt sich an dieser einen Fahrt nicht feststellen.

* Für die Google-Schätzung kannst du direkt nach dem Routenstart im Stand unter **⋮ → Angaben bei Abfahrt** eine Dauer eintragen. Mit aktivierter [Routes API](navigation.md#verkehr-und-routes-api-einrichten) kann die erste passende Schätzung als [Vergleichszeit](reports.md#google-fahrzeit-mit-verkehr) dienen.
* Der [persönliche Vergleich](reports.md#zeitvergleiche-und-datenschutz) kann mit einer früheren Fahrt auf der Strecke beginnen. PrioCar gewichtet die Aussage mit Blick auf die Anzahl und die Vergleichbarkeit der Fahrten. Der Verkehr wird automatisch eingeschätzt. Die lokale Speicherung ist anfangs eingeschaltet.

## 4. Reicht mein jetziges Tempo?

Bei gleichmäßiger Fahrt vergleicht die App deine [voraussichtliche Ankunft](arrival.md) mit dem nächsten Grünfenster. Je nach Datenlage zeigt sie die Zeit bis zur Linie und die erwartete Wartezeit. Für die Ankunft zählt der Beginn von Gelb. Der Countdown bis Rot läuft auch während Gelb.

### Dezente Hintergrundfarbe auf der Android-Auto-Medienkarte

Der Punkt zeigt die gemeldete Ampelfarbe. Die Tönung der Grafik und das Symbol zeigen, wie die Ankunft voraussichtlich ausfällt. [Grün mit Haken](arrival.md#farben-und-zeichen) bedeutet, dass es bei gleichem Tempo voraussichtlich passt. Bernstein warnt vor einem knappen Wechsel, Orange vor einem möglichen Halt. Die Tönung verschwindet bei unzureichenden Daten. Nie für Grün beschleunigen.

## 5. Mit einem Tipp in den Arbeitsweg starten

Unter **Fahrt & Daten → Kurzbefehle** kannst du **Nach Hause** und **Zur Arbeit** für den [Android-Startbildschirm einrichten](commute.md). Wähle je Ziel die Standardroute oder die externe Maps-App. Mit der Uhr neben Zuhause oder Arbeit vergleichst du [Abfahrtszeiten](planner.md#abfahrt-planen). Für die Übergabe an Maps kannst du vorher die Fahrtanzeige starten lassen.

## 6. Stop-and-go erkennen

Wenn du vor derselben Ampel wiederholt anfährst und hältst, meldet PrioCar [stockenden Verkehr](arrival.md#stockender-verkehr). Die Einschätzung zur Ankunft und der Ton pausieren. Die App benötigt dafür keinen gespeicherten Fahrtverlauf.

## 7. Die ruhigere Route wählen

Öffne [Routen vergleichen](planner.md#routen-vergleichen) vor dem Start oder während der Navigation. Bei mehreren Wegen zeigt PrioCar den Verlauf, die Dauer, die Strecke und bei ausreichender Abdeckung die [geschätzten Ampelstopps](route-options.md#was-zählt-als-erwarteter-stopp). Fehlende Beobachtungen zählen nie als freie Fahrt.

## 8. Ankunftszeit am Ziel mit Ampelwartezeiten

Die [Ankunftszeit](route-options.md#ankunftszeit-am-ziel) basiert auf den einzelnen Routenabschnitten. Ab fünf passenden Vergleichsfahrten kann die App die Schätzung anpassen. Hat sie zusätzlich die mittlere Wartezeit an der nächsten Ampel gelernt, berücksichtigt sie nur die voraussichtliche Abweichung davon. Die anfängliche Schätzung im Bericht bleibt erhalten.

## 9. Aus früheren Fehlprognosen lernen

**Fahrt & Daten → Lernen auf diesem Gerät** ist seit 2.22.1 bei der ersten Einrichtung eingeschaltet. Ist es aktiv, prüft PrioCar die Fehler für die jeweilige Zufahrt und Tageszeit. Eine [persönliche Korrektur](reports.md#lernen-an-kreuzungen) muss sich an späteren Tagen bewähren. Ohne aktuelle Ampeldaten gibt es keine persönliche Ersatzprognose.

### Lokale Datenbank für wiederkehrende Fahrten

PrioCar bewahrt Tageswerte zu Schaltfehlern und Halten auf dem Gerät auf, bis du sie löschst. Für die Schätzung zählen je Gruppe bis zu 18 der jüngsten Werte. Ein Wert von 30 Tagen vor der letzten Beobachtung zählt halb so viel wie diese. Kreuzungskennungen können Rückschlüsse auf deine Wege erlauben. Du kannst [Lerndaten sichern und übertragen](reports.md#lerndaten-sichern-und-übertragen) und [einzelne Kreuzungen oder alle Lerndaten löschen](reports.md#daten-löschen). Der Zielverlauf und die Vergleichsfahrten haben eigene Schalter.

## 10. Die richtige Einfahrt merken

Wähle beim gespeicherten Ort **Einfahrt merken**. Markiere eine [zweite Zielposition](commute.md#eine-einfahrt-statt-der-hausadresse-wählen) auf der Karte oder übernimm deinen Standort. Die bevorzugte Einfahrt gilt auch für Kurzbefehle und gespeicherte Ziele in PrioCar Navi. Adresse und Einfahrt zählen im Verlauf als ein Ort.
