# Ideen für PrioCar

**„Reicht mein Tempo für Grün?“** Bei gleichmäßiger Fahrt soll ein Blick genügen. Rollt die Schlange vor der Ampel immer wieder kurz an, soll die Anzeige ruhig bleiben. Beides hilft schon in der freien Fahrt, ohne Ziel und ohne Google-Schlüssel.

Die Vorschläge bauen auf [PrioCar 2.7.0](checks.md#version-270) auf. Was die App heute kann, steht in der [Anleitung](../README.md). Die Zahlenbeispiele für neue Funktionen sind frei gewählt.

## Vorschlag für die Reihenfolge

| Reihenfolge | Ideen | Nutzen |
|---|---|---|
| Zuerst | [6 · Stop-and-go](#6-stop-and-go-erkennen) und [4 · Ankunft bei Grün](#4-reicht-mein-jetziges-tempo) | Ankunft und Wartezeit einschätzen, solange das Tempo dafür stabil genug ist. |
| Für den Arbeitsweg | [5 · Kurzbefehle](#5-mit-einem-tipp-in-den-arbeitsweg-starten) und [10 · Einfahrt merken](#10-die-richtige-einfahrt-merken) | Vom Startbildschirm direkt zur richtigen Einfahrt, auch außerhalb der [Ampelabdeckung](signals.md). |
| Bei bestätigten Wechseln | [2 · Signalton](#2-ton-beim-wechsel-auf-grün) und [3 · Fahrtrückblick](#3-rückblick-nach-der-fahrt) | Einen Wechsel im Stand bemerken und nach der Fahrt sehen, wie gut die Prognosen waren. |
| Nach dem ersten Rückblick | [9 · Lokal lernen](#9-aus-früheren-fehlprognosen-lernen) und [8 · Ankunft am Ziel](#8-ankunftszeit-am-ziel-mit-ampelwartezeiten) | An späteren Fahrten prüfen, ob persönliche Korrekturen und geschätzte Wartezeiten helfen. |
| Bei mehreren Ampeln auf der Route | [1 · Grüne Welle](#1-grüne-welle) und [7 · Ruhigere Route](#7-die-ruhigere-route-wählen) | Erst zwei nahe Ampeln gemeinsam betrachten, später ganze Wege vergleichen. |

## 1. Grüne Welle

**Heute** sucht PrioCar [bis zu 250 m voraus](../lib/drive/lanes.dart) die nächste Ampel, die eindeutig zur Fahrtrichtung passt. Bei aktiver Route hilft der Verlauf hinter der Kreuzung, die richtige Signalgruppe für die Abbiegerichtung zu finden.

Auf der Standardroute könnte das Tempofeld am Handy künftig **26–29 km/h · 2 Ampeln** zeigen. Die kompakte Anzeige im Auto bleibt auf die nächste Ampel beschränkt.

1. Zunächst zwei verschiedene Haltelinien in Fahrtrichtung ermitteln. Die Entfernung jeweils entlang der verbleibenden Route messen. Mehrere Datenströme derselben Ampel nur einmal berücksichtigen.
2. Für beide Linien prüfen, welcher Tempobereich mit den Zeit- und Entfernungspuffern ins jeweilige Grünfenster passt. Den gemeinsamen Bereich nur bis zum aktuellen Tempo und höchstens bis zur eingestellten Obergrenze anzeigen. Die App erkennt keine Tempolimits.
3. Gibt es keine Überschneidung, bei der Einzelanzeige bleiben. Bei einem Halt, unklarer Abbiegung, Datenverlust oder neuer Route die gemeinsame Angabe sofort verwerfen. Eine dritte Ampel käme später infrage.

## 2. Ton beim Wechsel auf Grün

**Wenn ich bei Rot stehe, möchte ich den Wechsel bemerken.** Ein leiser Ton wäre unter **Fahrt & Daten** zuschaltbar und anfangs aus. Er erinnert daran, die Kreuzung zu prüfen. Die Ampel vor Ort entscheidet.

PrioCar müsste zuerst einen Halt bei Rot vor der passenden Linie erkennen. Ein Ton darf erst erklingen, wenn für dieselbe Signalgruppe ein neuer, zeitnah gemeldeter Grünbeginn vorliegt und das Auto noch steht. Dafür das Alter des [Schaltzeitpunkts](../lib/drive/signals.dart) prüfen. Auch ein erfolgreicher Abruf kann eine ältere Grünmeldung enthalten.

Die [gemeinsame Steuerung der Fahrt](../lib/drive/drive.dart) löst **einen Ton pro Wechsel** aus, auch wenn Handy und Auto gleichzeitig die Ampel zeigen. Erst ein neuer Halt bei Rot aktiviert den Ton erneut. Zeigt die erste Meldung bereits Grün, bleibt es still. Das gilt auch bei unklarer Zufahrt, nach einer Datenlücke, bei [Stop-and-go](#6-stop-and-go-erkennen), im Hamburg-Beispiel und beim Ablauf des Countdowns.

## 3. Rückblick nach der Fahrt

**Wie gut waren die Hinweise auf meiner Strecke?** Auch nach einer freien Fahrt könnte das Handy einen kurzen Bericht aus dem Arbeitsspeicher zeigen.

> **8 von 10 Wechseln auf 4 s genau** · im Mittel 2,3 s Abweichung
>
> 2 weitere ohne Prognose · 3 ohne spätere Bestätigung

* Pro Wechsel und Vorlaufzeit nur eine angezeigte Prognose zählen. Grünbeginn, Gelbbeginn und den Countdown bis Rot getrennt bewerten. Bei einem Grünfenster prüfen, ob die vorhergesagte Ankunft tatsächlich in die gemeldete Grünphase fiel.
* Nach dem Passieren einer Kreuzung bei laufender Fahrt noch kurz auf die Bestätigung warten. Sonst würden vor allem lange Stopps in die Statistik eingehen. Bleibt der Wechsel unbekannt, die Lücke ausweisen.
* Bei einer auffälligen Abweichung die Richtung nennen, etwa **„Grün kam 6 s später“**. Der [bisherige Test mit Hamburger Meldungen](forecast.md#vergleich-mit-gespeicherten-meldungen-aus-hamburg) liefert dafür eine Grundlage. Er bildet keine tatsächlich gefahrene Strecke ab.

### Wie viel Zeit habe ich gespart?

Der [Zielverlauf](../README.md#daten-und-datenschutz) zählt Routenstarts und Übergaben an Google Maps. Für den Zeitvergleich müsste PrioCar zusätzlich Abfahrt und Ankunft feststellen. Im Zweifel die Ankunft im Stand bestätigen lassen. **Pause** auf der Medienkarte wechselt lediglich zur normalen Benachrichtigung.

| Vergleich bei 25 min tatsächlicher Fahrzeit | Bezugswert | Aussage im Bericht |
|---|---:|---|
| Google Maps bei Abfahrt | 28 min | 3 min früher als erwartet |
| Median von 12 ähnlichen Fahrten ohne Ampelhinweise | 27 min | Geschätzt 2 min kürzer als üblich |

**Bei Abfahrt** die erste Schätzung für dieselbe Strecke samt Quelle festhalten. Die [laufende Ankunftszeit](#8-ankunftszeit-am-ziel-mit-ampelwartezeiten) darf sie nie überschreiben. Bis zur Ankunft zählen auch Rotphasen. Bei abgebrochener Fahrt, Umweg, Zwischenstopp oder ungeklärter Ankunft entfällt der automatische Vergleich.

**Wie kommt die Google-Schätzung in den Bericht?**

* Die [externe Maps-App](navigation.md#in-google-maps-fahren) erhält das Ziel und liefert keine Fahrzeit zurück. Die Dauer könnte man vor der Abfahrt im Stand eintragen.
* Für die integrierte Navigation lässt sich der Schlüssel bereits unter **Fahrt & Daten → [Google Maps in PrioCar](navigation.md#google-in-priocar-einrichten)** einrichten. Zuerst prüfen, ob PrioCar die angezeigte Schätzung übernehmen und speichern kann und darf.
* Eine zusätzliche [Verkehrsabfrage über die Routes API](https://developers.google.com/maps/documentation/routes/config_trade_offs) wäre separat freizuschalten und zunächst aus. Den Zugang in der App einrichten und getrennt prüfen. Ein geheimer Serverschlüssel gehört ausschließlich auf den Server. Vor der ersten Abfrage die übermittelten Ortsdaten und [möglichen Kosten](https://developers.google.com/maps/documentation/routes/usage-and-billing) erklären. Bei Ausfall bleibt die manuelle Eingabe verfügbar.

**Für den persönlichen Vergleich** könnte man auf Wunsch Fahrten mit und ohne Ampelhinweise abwechseln. Nur ähnliche Strecken, Wochentage, Abfahrtszeiten und Verkehrslagen vergleichen. Anzahl und übliche Spanne der Fahrzeiten nennen, auch längere Fahrten ausweisen. Bei zu wenigen Fahrten steht **Noch keine Vergleichsbasis**. Eine frühere Ankunft allein belegt keine Zeitersparnis durch PrioCar. Die beiden Ergebnisse bleiben getrennt.

Erst nach ausdrücklicher Zustimmung kurze Fahrtzusammenfassungen mit Streckenkennung lokal speichern. Sie lassen sich jederzeit löschen. Zielverlauf und [Lernen an Kreuzungen](#9-aus-früheren-fehlprognosen-lernen) bleiben davon unabhängig.

## 4. Reicht mein jetziges Tempo?

**Heute** zeigt das Handy je nach Datenlage einen [Tempobereich, einen Durchschnitt einschließlich Halt oder ein Vergleichstempo](forecast.md#so-liest-du-die-zahlen). In einzelnen Fällen steht dort schon **bei gleichem Tempo**. Neu wäre eine direkte Einschätzung für die Ankunft bei unveränderter Geschwindigkeit.

Bei **100 m Abstand** und 30 km/h dauert es rund 12 s bis zur Haltelinie. Beginnt das geschätzte Grün in 20 s, könnte das Handy **„An der Linie in 12 s · etwa 8 s Wartezeit“** zeigen. Das setzt freie Fahrt bis zur Linie voraus. Die Anzeige bleibt auch ohne Ziel nutzbar.

### Dezente Hintergrundfarbe auf der Android-Auto-Medienkarte

Der **Punkt** zeigt weiterhin die zuletzt gemeldete Ampelfarbe. Die **Tönung** betrifft nur die erwartete Ankunft. Bei Rot kann der Hintergrund also schon leicht grün sein, wenn die Ampel voraussichtlich vor der Ankunft umschaltet.

| Tönung im Ampelbereich | Kurzer Hinweis | Wann? |
|---|---|---|
| Grün | Passt voraussichtlich | Die gesamte Ankunftsspanne liegt mit Puffer innerhalb des Grünfensters. |
| Bernstein | Wechsel möglich | Die Spanne berührt den Anfang oder das Ende des Fensters. |
| Orange | Halt einplanen | Die Ankunft liegt voraussichtlich vor Grün oder nach Grünende. |
| Neutral | Keine Einschätzung | Das Tempo schwankt, die Zufahrt ist unklar oder die Daten reichen nicht aus. |

* Für alle Ansichten dieselbe Ankunftsspanne aus tatsächlichem Tempo, Weg zur Linie und Ortungsgenauigkeit berechnen. Mit dem gepufferten Grünfenster vergleichen. Der Countdown [Bis Rot](android-auto.md#so-liest-du-die-anzeige) schließt Gelb ein. Für die Ankunft zählt der Beginn von Gelb. Das gerundete Mindesttempo und **Ø inkl. Halt** lassen keinen direkten Schluss auf die Ankunft zu.
* Auf der Karte am Handy reicht eine Zeile. Türkis, Gold und Grau behalten ihre Bedeutung für die Temposchätzung. In [Medienkarte und Widget](android-auto.md#medienkarte-und-widget) nur den Ampelbereich der Grafik tönen. Ein kleines Symbol macht die Aussage auch ohne Farbe lesbar. Zahlen, goldenes **≈** und optionale Kamerazeile bleiben unverändert. PrioCar Navi könnte das Symbol am Ampelfeld übernehmen.
* Die [Benachrichtigung und der Medienplayer auf dem Handy](android-auto.md#auf-dem-handy-ohne-android-auto) könnten den kurzen Hinweis als Text zeigen, wenn Platz ist. Android kann das Bild beschneiden. Bei kleinen Schwankungen Flackern vermeiden, bei Datenverlust oder [Stop-and-go](#6-stop-and-go-erkennen) sofort neutral werden.

**Gelb beginnt in 10 s, Rot in 13 s.** Bei einer Ankunft in 12 s darf die Anzeige trotz laufendem Countdown kein passendes Grün signalisieren. Nie für Grün beschleunigen.

## 5. Mit einem Tipp in den Arbeitsweg starten

**Heute** gibt es [Zuhause, Arbeit, gespeicherte, häufige und letzte Ziele](../README.md#ziele-speichern-und-wiederfinden) auf dem Handy und in PrioCar Navi. Auf dem Handy öffnet ein Tipp die Vorschau. Im Auto startet die Auswahl bereits die Standardroute.

Neu wären zwei Kurzbefehle **Zur Arbeit** und **Nach Hause** auf dem Android-Startbildschirm. Im Stand einmal den gewünschten [Navigationsmodus](navigation.md) festlegen. Zur Wahl stehen die Standardroute, die eingerichtete Google-Navigation auf dem Handy und die externe Maps-App.

Für externe Navigation wäre **Fahrtanzeige vor Maps starten** eine passende Option direkt in der Zielvorschau. PrioCar prüft im Vordergrund die Berechtigungen und wartet auf den Start der Anzeige. Scheitert er, kann man bewusst ohne Anzeige fortfahren. Der Medienplatz bleibt für Musik frei. Google Maps berechnet den Weg selbst.

**Nach einem Umzug** soll der Kurzbefehl die neue Adresse verwenden. Dazu beim Antippen die aktuelle Zuordnung aus den [gespeicherten Orten](../lib/drive/places.dart) lesen. Geänderte Ziele einmal bestätigen lassen, bei gelöschten die Auswahl öffnen. Auch bei einem Anbieterwechsel die Fahrt höchstens einmal im aktiven Verlauf zählen.

## 6. Stop-and-go erkennen

**Grün, aber die Schlange steht noch.** Wer 80 m vor der Linie mehrmals anfährt und wieder hält, sieht im Idealfall **„80 m · stockender Verkehr“**. Eine ständig springende Ankunftszeit hilft hier wenig.

* Aus den letzten zuverlässigen GPS-Messungen erkennen, ob das Auto vor derselben Linie mehrmals kurz anfährt und hält. Einzelne Positionssprünge im Stand ignorieren.
* Bei stockendem Verkehr die Entfernung, die frisch gemeldete Ampelfarbe und auf dem Handy das graue Vergleichstempo anzeigen. Tönung und Ton aussetzen. Aus dem eigenen Tempo lässt sich keine Schlangenlänge ableiten.
* Erst nach gleichmäßiger Weiterfahrt die Ankunft wieder berechnen. Beim Wechsel der Zufahrt oder nach einem GPS-Ausfall das bisherige Bewegungsmuster verwerfen. Dazu braucht es keinen gespeicherten Fahrtverlauf.

## 7. Die ruhigere Route wählen

**Lohnt sich eine Minute Umweg für drei Stopps weniger?** Bei ähnlich gut erfassten Strecken könnte die Zielvorschau die Wahl erleichtern.

| Standardroute | Dauer | Erwartete Stopps | Ampeln mit Schätzung |
|---|---:|---:|---:|
| Über die Hauptstraße | 22 min | etwa 5 | 9 von 10 bekannten |
| Am Kanal entlang | 23 min | etwa 2 | 8 von 9 bekannten |

PrioCar wertet bisher [eine OSRM-Route](../lib/drive/route.dart) aus. Auf dem Handy ließen sich auf Wunsch Alternativen abfragen. Die gewählte Standardroute könnte PrioCar Navi wie bisher übernehmen.

Für die erste Ampel die aktuelle Meldung nutzen, sofern sie zur Zufahrt passt. Für spätere Kreuzungen aus vergleichbaren Beobachtungen zur selben Tageszeit die Wahrscheinlichkeit eines Halts schätzen. Die Summe ergibt die erwartete Zahl der Stopps an den erfassten Ampeln. Eine Strecke außerhalb der Abdeckung hat eine unbekannte Zahl von Stopps. Bei großen Datenlücken oder ähnlich unsicheren Ergebnissen nur Fahrzeit und Entfernung vergleichen.

## 8. Ankunftszeit am Ziel mit Ampelwartezeiten

**Heute** übernimmt PrioCar die Dauer der Standardroute von OSRM und schätzt die Restzeit proportional zur verbleibenden Strecke. [PrioCar Navi](android-auto.md#vollbild-mit-priocar-navi) gibt diese Schätzung an Android Auto weiter. In der integrierten Google-Navigation zeigt Google die Ankunftszeit selbst an.

Als Erstes könnte die Ankunft auf der Standardkarte des Handys neben der Reststrecke stehen. Die Schätzung bei Abfahrt für den [Rückblick](#3-rückblick-nach-der-fahrt) festhalten. Bei verlassener Route die Zeit ausblenden, nach der Neuberechnung die laufende Anzeige aktualisieren.

Danach die Restzeit möglichst je Streckenabschnitt bestimmen. Ein Kilometer auf einer Nebenstraße kostet oft mehr Zeit als ein Kilometer auf einer Schnellstraße. Anhand tatsächlich beobachteter Abweichungen ließe sich eine Spanne wie **08:31–08:34 Uhr** ableiten.

Sind in der Restzeit für diese Zufahrt üblicherweise 20 s Wartezeit enthalten und heute 35 s zu erwarten, beträgt die Korrektur zunächst +15 s. Bei jeder Aktualisierung nur die verbleibende Verzögerung berücksichtigen, damit die bereits verstrichene Wartezeit nur einmal zählt. Nach der Haltelinie entfällt die Korrektur. Ist der bereits enthaltene Anteil unbekannt, bleibt die Basisschätzung bestehen.

## 9. Aus früheren Fehlprognosen lernen

**Heute** erkennt die [Live-Prognose](../lib/drive/forecast.dart) aus den letzten Schaltungen bereits wechselnde Phasenlängen und manche Änderungen des Schaltplans. Neu wäre die Auswertung wiederholter Fahrten an derselben Kreuzung.

Auf dem **Arbeitsweg** erwartet PrioCar morgens Grün in 20 s. Bei fünf Besuchen kommt Grün nach 24, 23, 25, 24 und 24 s. Der typische Fehler beträgt +4 s. Bei den nächsten Fahrten könnte die App prüfen, ob eine etwas spätere Prognose besser trifft. Für die Gegenrichtung, die Linksabbiegerspur und den Abend fehlen noch eigene Beobachtungen.

### Lokale Datenbank für wiederkehrende Fahrten

1. **Besuche unterscheiden.** Für eine eindeutig erkannte Zufahrt Kreuzung, Signalgruppe, Fahrtrichtung, Wochentagsgruppe und grobes Zeitfenster festhalten. Gleiche Schaltungen aus mehreren Datenströmen anhand von Kreuzung, Gruppe, Phase und Schaltzeitpunkt zusammenführen. Ein Halt mit vielen Bildschirmaktualisierungen zählt als ein Besuch.
2. **Fehler messen.** Je Vorlaufzeit die ursprüngliche Prognose und den später bestätigten Schaltzeitpunkt wie im [Rückblick](#3-rückblick-nach-der-fahrt) vergleichen. Die Verzögerung bis zum eigenen Anfahren separat betrachten. GPS, ein unveränderter Abruf und ausbleibende Meldungen belegen weder einen Wechsel noch eine Grünverlängerung.
3. **Vorsichtig anpassen.** Den Median der Abweichungen mit Vorzeichen bilden. Bei wenigen Beobachtungen nur schwach korrigieren, bei starker Streuung die Unsicherheit erhöhen. Neuere Besuche stärker gewichten. Bei geändertem Schaltplan die Korrektur zurücksetzen.
4. **An späteren Tagen prüfen.** Original und Korrektur zunächst parallel berechnen. Für dieselben neuen Fälle den absoluten Fehler und den Anteil verwertbarer Schätzungen vergleichen. Die Korrektur nur übernehmen, wenn der Fehler sinkt. Zu früh angekündigtes Grün und zu spät angekündigtes Gelb dürfen jeweils nicht häufiger vorkommen. Bei Verschlechterung zur Live-Prognose zurückkehren.
5. **Nur echte Begegnungen einbeziehen.** Das Hamburg-Beispiel, unklare Zufahrten und die zur Entwicklung verwendeten [Hamburger Testdaten](forecast.md#vergleich-mit-gespeicherten-meldungen-aus-hamburg) ausschließen. Bei fehlenden Live-Daten bleibt die aktuelle Phase unbekannt.

Unter **Fahrt & Daten → Lernen auf diesem Gerät** könnte pro Kreuzung **„18 Besuche · mittlerer Fehler von 5 auf 3 s gesunken“** stehen. Lernen wäre zunächst ausgeschaltet. Die lokale Datenbank käme ohne Adressen, genaue Pendelzeiten und GPS-Spuren aus, bliebe von Backups ausgeschlossen und würde alte Werte automatisch verwerfen. Einzelne Kreuzungen oder alle Lerndaten ließen sich löschen.

## 10. Die richtige Einfahrt merken

**Die Adresse stimmt, aber die Tiefgarage liegt in der Seitenstraße.** Heute kann man beide Punkte als [eigene Orte speichern](../README.md#ziele-speichern-und-wiederfinden). Bequemer wäre eine zweite Zielposition direkt bei **Arbeit**.

Im Stand die Einfahrt durch langes Drücken auf der Karte markieren oder vor Ort die aktuelle Position übernehmen. In der Vorschau die beiden Punkte **Adresse** und **Einfahrt** zeigen. Wer immer zur Garage fährt, kann die Einfahrt als Standard für den [Kurzbefehl](#5-mit-einem-tipp-in-den-arbeitsweg-starten) und PrioCar Navi festlegen.

An den gewählten Routendienst geht der ausgewählte Zielpunkt. Unter **Häufig** bleibt es ein Ort. Wird die Einfahrt gelöscht, gilt wieder die Adresse. Bei einer neuen Arbeitsadresse die bisherige Einfahrt verwerfen. Dafür braucht die App keine automatische Aufzeichnung von Parkpositionen.
