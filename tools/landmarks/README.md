# Hamburg landmark assets

PrioCar Lite and Full both ship **520 tour locations in all 104 Hamburg quarters and seven districts**. Full also includes [250,000 additional buildings](region/README.md). Android builds use the checked-in assets and need no Python or geodata download. The [German guide](../../docs/hamburg-3d.md) covers the viewer, map settings and [tour order](../../docs/hamburg-3d.md#alle-orte). The instructions below rebuild the original tour.

## Rebuild offline

Run from the repository root with Python 3.11. Keep source data and generated comparisons outside the checkout. The two inputs to `export.py` are the colour-sampled CityGML records (`details.jsonl`) and OSM building outlines (`osm.jsonl`). Once prepared, they suffice for repeated builds without network access.

The following versions match the modelling environment. For offline installation, supply a local wheel directory with `--no-index --find-links /path/to/wheels`.

```sh
python -m pip install numpy==1.26.3 mapbox-earcut==2.1.0 shapely==2.2.0 pyproj==3.7.2 \
  lxml==5.1.0 Pillow==12.3.0 osmium==4.4.0 requests inflate64==1.0.4
T=tools/landmarks
DATA=/path/to/landmark-inputs
WORK=$(mktemp -d)
```

Skip this step if you already have both JSONL files. For an offline import, use the five LGV releases listed in [city_zip.py](city_zip.py). Unpack them under `$DATA/cache/1` through `$DATA/cache/5`. Preserve the tile folders, for example `1/6434/6434.gml` with its sibling `images/` directory. Missing source images can silently remove surface tints.

```sh
python "$T/footprints.py" "$DATA/hamburg-latest.osm.pbf" "$DATA/osm.jsonl"
python "$T/city.py" "$DATA/cache" "$T/catalog.json" "$DATA/survey" --colors
```

For a first import with network access, append `--download` to the `city.py` command. [city_zip.py](city_zip.py) reads the central directories of the pinned LGV releases and fetches the necessary ZIP entries by range. The 232 selected tiles alone contain about 12 GB of uncompressed GML. Reusing the cache saves downloading those files again. The importer fails if it cannot find a required building. Keep both generated JSONL inputs and record their source versions when making a release.

### Compare a build with the shipped assets

Build into a temporary directory first. The default is one worker. `--workers 4` builds survey meshes in four processes and later projects roof outlines using four threads. Reduce the count on machines with less RAM.

```sh
python "$T/export.py" "$DATA/survey/details.jsonl" "$DATA/osm.jsonl" \
  --workers 4 --assets "$WORK/models" --tour "$WORK/hamburg.json"
(
  set -e
  for file in hamburg.pc3 coverage.bin clearance.json replaced.txt
  do
    cmp "$WORK/models/$file" "android/app/src/libre/assets/landmarks/$file"
  done
  cmp "$WORK/hamburg.json" assets/hamburg.json
)
python -m unittest tools.landmarks.test_sources tools.landmarks.test_pack
```

The tests check the source registries and the **checked-in** pack. For an intentional update, omit both `--assets` and `--tour` to write the app assets, rerun the tests and review the map. A newer OSM extract can change both the coverage mask and the replacement IDs. The reference Hamburg Geofabrik extract has replication timestamp `2026-12-20T21:21:20Z` and SHA-256 `bd893e5a3b30ec06057faf723fc27a51571847c6db132d458b42d392688b708c`.

## How the models are built

* [catalog.json](catalog.json) groups 706 municipal building IDs into 503 sites. Each ID must occur exactly once in [city_tiles.json](city_tiles.json), under its area and tile. A new survey release may change these IDs. Related wings share a local origin. `style`, optional wall and roof colours in `finish`, and optional floor spacing in `storey` control the appearance.
* [survey.py](survey.py) builds 498 of these sites from the measured walls and roofs. It triangulates each face on its dominant plane and retains interior rings. [facades.py](facades.py) fits windows, arches and sills to the wall planes. [mills.py](mills.py) adds the upper works of three windmills, [storage.py](storage.py) reconstructs the shafts and galleries of two water towers, and [bunker.py](bunker.py) adds the solar collectors, steelwork and glazing of the Energiebunker. [signal_box.py](signal_box.py) reconstructs the glazed control decks and the service wing of Stellwerk Alte Süderelbe from the measured roof outlines and [Christoph Bellin’s photographs](https://bildarchiv-hamburg.com/photo/gebaeude-stellwerk-europas-groesstem-containerbahnhof-alte-suederelbe-hamburg-71drYn16F7).
* The other five sites use survey footprints to place custom geometry from [stadium.py](stadium.py), [marco.py](marco.py) and [water.py](water.py). The registries in [icons.py](icons.py), [signature.py](signature.py) and [neuwerk.py](neuwerk.py) contribute 17 independent models. This makes 22 hand-built models in total. The island of Neuwerk lies outside the municipal survey.
* [stops.json](stops.json) sets the tour order, model key, optional display title, district, quarter and initial bearing. Keep one entry per model. [tour.py](tour.py) derives camera centres, widths and heights from the finished geometry and writes `assets/hamburg.json`. Tour numbers follow this file's order. Mesh batch order differs.

## Map integration

* [mask.py](mask.py) writes individual OSM way and relation IDs to `replaced.txt`. The PBF extract preserves negative levels and layers that are missing from finished vector tiles. Underground features are suppressed by individual ID only. Never suppress a merged ID ending in zero, which can cover a whole neighbourhood.
* `coverage.bin` combines the ground outlines with projected survey meshes, including upper storeys over street passages. On zoom 13 and 14 OpenFreeMap tiles, `LandmarkTiles` tests each polygon and its holes separately. At 75% coverage it marks the polygon `hide_3d`, retaining the flat footprint. Untagged zoom 13 parent polygons can fuse a whole row of houses. For these, an overlap of at least 1% and 16 square tile units also keeps that component flat while finer tiles load. This applies to network responses and previously downloaded areas. Recheck the vector tile schema and increment `OfflineTiles.LANDMARK_CACHE` when changing the transform or the footprints.
* [label_clearance.py](label_clearance.py) samples high points in the packed meshes for `clearance.json`. Together with collision boxes along building outlines they help MapLibre fit street names into visible gaps. Regenerate just this file with `python tools/landmarks/label_clearance.py`. Navigation and the tour share the same camera depth range, so nearer buildings can occlude the selected site.
* `hamburg.pc3` is an uncompressed, memory-mapped Android asset. The 16-byte header contains the eight-byte signature, batch count and total bytes. Each 48-byte entry carries a double-precision origin, four bounds, vertex count, coarse and total index counts, and byte offset. Each 10-byte vertex stores signed centimetres, RGB and a light flag. Indices are local unsigned 16-bit integers. All fields are little-endian.
* [city.cpp](../../android/app/src/main/cpp/city.cpp) culls batches in clip space before upload, selects full detail at zoom 15.4 and reclaims unused GPU buffers. The C++ layer host headers must match the pinned MapLibre OpenGL AAR.

### Town hall flags

The Hamburg tower and Harburg gable carry animated Palestinian flags from version 2.28.0. The flags are artistic additions to the map. The model data contains the original Hamburg mast. The renderer adds the Harburg staff. Keep the old static pennant out of `icons.py`. Each mount in [town_flags.hpp](../../android/app/src/main/cpp/town_flags.hpp) uses a model origin and local metre offsets. Check these offsets when rebuilding either roof. The 2:1 fabric and the triangle extending one third along it follow the [flag construction drawing](https://commons.wikimedia.org/wiki/File%3AFlag_of_Palestine_%28construction_sheet%29.svg).

The cloth simulation advances on a monotonic clock. The GPU shades both sides in the same depth buffer as the buildings. While a flag is in view, the renderer requests new frames even with a stationary map. Pan away or pause the map to stop those requests.

Run the simulation checks from the repository root with assertions enabled.

```sh
g++ -std=c++17 -O2 tools/landmarks/test_flags.cpp -o "$WORK/test_flags"
"$WORK/test_flags"
```

With the debug and test packages installed, enable Android animations and run the render check on a device with map tiles available.

```sh
adb shell am instrument -w -e class de.nabil.priocar.FlagMotionTest -e flags true \
  de.nabil.priocar.test/androidx.test.runner.AndroidJUnitRunner
```

This checks moving cloth on a stationary map at both sites by day and night, then checks that the renderer can go idle at the Elbphilharmonie. Stills are under `cache/flag-motion`. Pass `-e flagFilm true` to capture a timed image sequence and a concat manifest.

## Review on the map

For a quick model-only preview install `moderngl` with headless EGL and run `python "$T/preview.py" icons elphi "$WORK/elbphilharmonie.png" --night`. Check the actual map on an isolated emulator with the matching debug app and instrumentation installed. These captures use the normal map tiles and omit Flutter controls. Look for clipped roofs, duplicate buildings, street names crossing façades and incorrect day or night lighting. Check route overlays and [Android Auto projection](../projection_test/README.md) separately.

The widget test exports the initial camera for every stop at 640 × 320 dp. Send those poses to the emulator before running `citySheet`. Both `citySheet` and `cityGallery` accept `-e cityIndices 95,140` with **one-based** stop numbers separated by commas. In 2.26.0 these select Altes Fährterminal Altona and Christianeum.

```sh
PRIOCAR_TOUR_POSES="$WORK/poses.json" flutter test test/landmark_tour_test.dart
adb shell -T "run-as de.nabil.priocar sh -c 'cat > cache/tour-poses.json'" < "$WORK/poses.json"
RUNNER=de.nabil.priocar.test/androidx.test.runner.AndroidJUnitRunner
CLASS=de.nabil.priocar.LandmarksTest
adb shell am instrument -w -e class "$CLASS" -e landmarks true \
  -e citySheet true -e cityIndices 95,140 "$RUNNER"
adb shell am instrument -w -e class "$CLASS" -e landmarks true \
  -e cityGallery true -e cityIndices 95,140 "$RUNNER"
adb shell -T "run-as de.nabil.priocar sh -c 'cd cache && tar cf - city-sheet-*.png city-place-*.png'" | tar -xf - -C "$WORK"
```

Always include `-e landmarks true` and choose one capture mode per command. Use a fresh cache or pull only the requested filenames to avoid mixing in earlier runs.

| Mode | Output under the debug app's `cache/` |
| --- | --- |
| `-e landmarks true` alone | Standard map and style checks in `city-*.png` |
| `-e citySheet true` | `city-sheet-95.png` etc. Omitting `cityIndices` captures all 520 stops. |
| `-e citySheet true -e cityAngles 14,22` | Five additional bearings per stop in `city-angles-14-1.png` etc. The last number counts 60° steps. This replaces the normal sheet selection. |
| `-e cityGallery true` | At 1440 × 900, `city-place-95.png`, `city-place-95-off.png` and `city-place-95-night.png` show the same camera in daylight, with buildings off and at night. Without indices this runs the preset gallery. The gallery reads the packaged tour directly. |
| `-e cityFilm true` | Three simulated camera orbits in `city-film/`. The 60 fps time base describes the export sampling interval. Device frame rate must be measured separately. |

## Sources and limits

The [Hamburg LoD3.0-HH city model](https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17) and [orthophotos](https://geodienste.hamburg.de/wms_dop_zeitreihe_unbelaubt?SERVICE=WMS&REQUEST=GetCapabilities) are from Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung, under [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0). The 2020 survey supplies geometry and colour samples. The 2026 imagery helped check proportions and details. We simplified and supplemented geometry, adjusted colours and modelled architectural details. The pack contains no photographs. Later alterations can be missing. Façade openings, lighting and mill sail positions are illustrative. Heights are relative to the local building base. See [visual and architectural references](../../docs/hamburg-3d.md#details-nach-fotos-und-bauzeichnungen).

Building matching uses © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright) via [Geofabrik Hamburg](https://download.geofabrik.de/europe/germany/hamburg.html). The derived [replacement ID list](../../android/app/src/libre/assets/landmarks/replaced.txt) is under [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). The map uses [OpenFreeMap](https://openfreemap.org/), © [OpenMapTiles](https://openmaptiles.org/) and [MapLibre Native](https://github.com/maplibre/maplibre-native/tree/android-v13.8.0) ([BSD-2-Clause](../../android/app/src/libre/assets/landmarks/maplibre-LICENSE.md)).
