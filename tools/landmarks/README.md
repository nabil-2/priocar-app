# Hamburg landmark assets

The Android build uses the checked-in assets. It does not need a geodata download or a Python environment. See the [German guide, location list and credits](../../docs/hamburg-3d.md) for user-facing instructions and source licences.

## Regenerating the models

Use a Python 3.11 environment with `numpy`, `mapbox-earcut`, `shapely>=2.1`, `pyproj`, `lxml`, `Pillow`, `osmium`, `requests` and `inflate64`. The optional model preview also uses `moderngl` with headless EGL. Work from the repository root and keep downloaded files outside the checkout. The original build used the Hamburg Geofabrik OSM extract from 20 December 2026. A later extract can change the matching IDs.

```sh
WORK=$(mktemp -d)
T=tools/landmarks
python "$T/footprints.py" /path/to/hamburg-latest.osm.pbf "$WORK/osm.jsonl"
python "$T/city.py" "$WORK/cache" "$T/catalog.json" "$WORK/survey" --download --colors
python "$T/export.py" "$WORK/survey/details.jsonl" "$WORK/osm.jsonl"
python -m unittest tools.landmarks.test_sources tools.landmarks.test_pack
python "$T/preview.py" icons elphi "$WORK/elbphilharmonie.png" --night
```

For a comparison build pass both `--assets "$WORK/models"` and `--tour "$WORK/hamburg.json"` to the exporter. Use `cmp` on all generated assets and the tour catalog. The source importer can instead read unpacked official CityGML and texture directories without `--download`. The range reader caches the required files from the municipal archives. The official files are large. Reuse the cache between runs.

## Geometry and IDs

* `icons.py`, `signature.py`, `stadium.py`, `marco.py` and `water.py` build 21 landmarks with local geometry in metres. The last five structures use the survey footprint for placement. Reference photographs are not distributed. `survey.py` builds the other 73 models from the selected CityGML records, using the dominant plane for each surface, retaining holes and mapping wall openings to local planes. Façade decoration and lighting are illustrative.
* The catalog keys refer to the LGV release in [city.py](city.py). Update `city_tiles.json` if changing the set of records. Its area and tile numbers locate the source files. A reissue may change the cadastral identifiers. The tile loader fails on missing IDs.
* Navigation and the orbit viewer share the same camera depth range. The map draws roads, traffic and names first, then the building surfaces, and finally route guidance and markers. When the map tilts, transparent collision boxes along building outlines help MapLibre place complete road names in visible gaps.
* `label_clearance.py` samples the heights of towers and stepped roofs from `hamburg.pc3`. The exporter includes these extra collision points in `clearance.json`. To regenerate them independently, run `python3 tools/landmarks/label_clearance.py`.
* `mask.py` matches single-building IDs to OSM features in `replaced.txt`. The extract preserves negative levels and layers that are unavailable on the finished vector tile. Only the matching IDs are excluded for underground structures, so the land above them remains available for other buildings. A merged ID ending in zero can cover a whole neighborhood. Never suppress it by ID. The exporter also writes `coverage.bin` from the matched footprints and the projected survey meshes, including upper storeys over street passages. On zoom 13/14 OpenFreeMap tiles, `LandmarkTiles` separates each covered polygon and its holes from the rest of the feature, assigning the existing `hide_3d` property when at least 75% of the polygon is covered. This preserves the footprint on flat maps. The same transform runs on network responses and previously downloaded areas. Recheck the MVT schema and increment `OfflineTiles.LANDMARK_CACHE` when changing the transform or the footprints, so the MapLibre cache picks up the changes.
* The model file is an uncompressed, memory-mappable Android asset. Its 16-byte header contains the eight-byte signature, batch count and total number of bytes. Each 48-byte entry carries a double-precision origin, four bounds, vertex count, coarse and total index counts, and byte offset. Each 10-byte vertex stores signed centimetres, RGB and a light flag. Indices are local unsigned 16-bit integers. All fields are little-endian. The renderer culls in clip space before uploading geometry, selects detail by zoom and reclaims buffers when they leave the view. The C++ layer host headers must match the pinned MapLibre OpenGL AAR.
* Check the actual map using the Android instrumentation class `de.nabil.priocar.LandmarksTest` with `-e landmarks true`. The test writes `cache/city-*.png` on a debug emulator with live map tiles. Add `-e cityFilm true` to sample three camera orbits to `cache/city-film/`. Review the skyline, directional lighting, daylight and night façades, and street, label and route ordering after any change. The 60 fps export time base measures the sampling interval, not device performance.

## Reviewing every tour stop

The widget test can record the exact initial camera for every location at 640 × 320 dp. On an isolated emulator with the debug app and its instrumentation installed, run the following from the repository root.

```sh
WORK=$(mktemp -d)
PRIOCAR_TOUR_POSES="$WORK/poses.json" flutter test test/landmark_tour_test.dart
adb shell -T "run-as de.nabil.priocar sh -c 'cat > cache/tour-poses.json'" < "$WORK/poses.json"
adb shell am instrument -w -e class de.nabil.priocar.LandmarksTest \
  -e landmarks true -e citySheet true de.nabil.priocar.test/androidx.test.runner.AndroidJUnitRunner
adb shell -T "run-as de.nabil.priocar sh -c 'cd cache && tar cf - city-sheet-*.png'" | tar -x -C "$WORK"
```

The PNG numbers follow the [location list](../../docs/hamburg-3d.md#die-94-orte). Check framing, rooflines and the surrounding map. The exported images show the map without the Flutter controls. Use the [projection tests](../projection_test/README.md) to check the signed Android Auto map separately.

To compare five other starting angles for selected stops, add `-e cityAngles 14,22` to the sheet command and pull `cache/city-angles-*.png`. The filenames give the stop number and the number of 60° steps from its original bearing.
