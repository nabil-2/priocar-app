# 3D-Fahrzeuge

Die neun [Fahrzeugmodelle](../../docs/vehicles.md) sind eigene Annäherungen. Die Python-Dateien beschreiben Karosserien, Aufbauten, Räder, Leuchten und Anbauteile. Die App enthält fertige Netze und Vorschaubilder. Für einen normalen App-Build sind weder Python noch Node.js erforderlich.

## Modelle und Vorschaubilder erneuern

Aus dem Stammverzeichnis der App mit Python 3, Node.js und Playwright mit installiertem Chromium ausführen. Für `playwright` kann alternativ der Modulpfad in `PW` gesetzt werden.

```sh
python3 -B tools/garage/models.py
THUMB=1 OUT="$PWD/assets/garage" node tools/garage/render.cjs gt3rs spider lc70 g63 s63 bodo rs3 rs6 rs7
```

Beide Programme nehmen auch eine einzelne Modell-ID an. Ohne `THUMB` erzeugt das zweite Programm PNG-Ansichten für die Sichtprüfung. Die Website übernimmt Modelle, Vorschaubilder, Shader und WebGL-Vorschau mit `bash ../priocar-website/tools/garage.sh` aus einem benachbarten Checkout.

## Geometrie und Licht

* Ein Meter entspricht einer Einheit. Die Y-Achse zeigt nach oben, das Auto fährt in Richtung −Z. Der Ursprung liegt mittig zwischen den Stoßfängern auf der Fahrbahn.
* Eine `.pcar`-Datei enthält eine gzip-komprimierte Folge von Dreiecken. Jeder Eckpunkt enthält auf 32 Bytes Position und Normale als je drei Little-Endian-Floats sowie je vier Bytes für Farbe und Material. [AvatarMesh](../../android/app/src/main/kotlin/de/nabil/priocar/AvatarMesh.kt) prüft Größe und Geometrie beim Laden.
* [Android](../../android/app/src/main/kotlin/de/nabil/priocar/AvatarRenderer.kt) und [WebGL](studio.js) verwenden die gleichen [Shader](../../android/app/src/main/assets/garage/). Die Reflexe entstehen rechnerisch. Es werden keine Fotos oder Umgebungsaufnahmen geladen.

## Aufnahmen für die Website

[AvatarFilmTest](../../android/app/src/androidTest/java/de/nabil/priocar/AvatarFilmTest.kt) beschreibt die Befehle für die zwei Filme der Standardkarte. Der Test läuft nur auf ausdrücklichen Aufruf. Er setzt auf einem virtuellen Display die Animationszeit in 50-ms-Schritten und speichert 220 Bilder. Das ergibt bei 20 Bildern pro Sekunde elf Sekunden. Die Abspielgeschwindigkeit sagt nichts über die Bildrate des jeweiligen Geräts aus. Standort und Ampelwechsel sind simuliert. Die Karte verwendet reale Hamburger Kartendaten. Bei einer Veröffentlichung müssen diese Angaben und die Kartenquellen sichtbar bleiben.
