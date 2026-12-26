# Luftbildindex nachbauen und prüfen

Die App nutzt die [Ländergrenzen des BKG](https://gdz.bkg.bund.de/index.php/default/digitale-geodaten/verwaltungsgebiete/verwaltungsgebiete-1-250-000-mit-einwohnerzahlen-stand-31-12-vg250-ew-31-12.html) aus VG250-EW vom 31.12.2025. Quelle und Bearbeitung sind im [Bildnachweis](../../docs/aerial.md) angegeben. Der Index enthält nur Umrisse. Das Archiv mit dem Ebenensatz bleibt außerhalb des Repositorys.

Für die folgenden Befehle im Projektstamm wird das Archiv im Shape-Format in ETRS89/UTM 32N als `VG250_ZIP` angegeben. Python benötigt pyshp, pyproj und Shapely ab 2.1 mit GEOS ab 3.12. Der JVM-Test verwendet Kotlin und ein JDK ab 17.

```bash
work=$(mktemp -d)
sources=android/app/src/libre/kotlin/de/nabil/priocar
index=android/app/src/libre/assets/aerial-v1.bin
python3 tools/aerial/build_aerial.py "$VG250_ZIP" "$work/aerial.bin"
cmp "$work/aerial.bin" "$index"
kotlinc "$sources/AerialGrid.kt" "$sources/AerialProvider.kt" tools/aerial/CheckAerial.kt -include-runtime -d "$work/check.jar"
java -jar "$work/check.jar" "$index"
```

Der Test prüft die Quellenauswahl an 17 öffentlichen Beispielorten bei Zoom 14 bis 18 sowie Grenzübergänge, Außengebiete und fehlerhafte Kachelpfade. Er stellt keine Netzwerkanfragen. Die Reihenfolge von Polygonen und Rundungen kann sich bei aktualisierten Geometriebibliotheken ändern. Bei einem neuen Datenstand auch die Quellenangaben, das Formatkennzeichen und den Kachelnamensraum überprüfen.

Auf Android prüft `AerialTilesTest` Ebenenreihenfolge, Bildgröße, fehlende Nachbarkacheln, Transparenz und Cache-Vorgaben. Für die Sichtprüfung zusätzlich mit **Kartenebenen → Satellit** die gleiche Position zuerst von oben und dann geneigt ansehen, 3D-Gebäude umschalten und im Grenzbereich Bremen/Niedersachsen schwenken. Die Quellenzeile soll sich pro Anzeige ändern. Mit **Nur offline suchen und routen** darf kein Aufruf eines Landesdienstes entstehen.
