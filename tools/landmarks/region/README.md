# Additional Hamburg buildings

This layer extends the existing [520-site tour](../README.md). Each row in
[selection.tsv](selection.tsv) is one distinct municipal `bldg:Building`.
Wings, roof faces and windows do not count as separate buildings. The tour
remains curated, with its original detail, camera positions and numbering.

## Inputs and selection

The [Hamburg LoD3.0-HH city model](https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17)
supplies measurements and colour samples. Source © Freie und Hansestadt Hamburg,
Landesbetrieb Geoinformation und Vermessung (LGV), [dl-de/by-2-0](https://www.govdata.de/dl-de/by-2-0).
The survey dates to 2020. We select and triangulate measured walls and roofs,
simplify distant silhouettes, adjust colours and add illustrative architectural
details and night lighting. Later alterations may be missing. No photographs
are distributed.

The ranking and facade hints use © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)
via [Geofabrik Hamburg](https://download.geofabrik.de/europe/germany/hamburg.html).
The derived selection table is available here under
[ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/), with attribution to
both sources. It records the LGV zone, tile, zero-based object ordinal,
survey ID, optional facade family, OpenStreetMap relevance bits and rank.
The dated input was 2026-12-24 21:21:14 UTC, SHA-256
`6b1c0ffdd8140f3baa4c07efa544d5f0a01f6470ea32d92e045a38bae78baeb9`.
A live extract changes over time. Use the checked-in table to reproduce the
pack independently of changes in OpenStreetMap.

The five [pinned archives](survey.sha256) contain 566,121 building records
across 859 tiles. 566,043 yielded usable footprints with 565,987 distinct IDs.
[rank.py](rank.py) requires walls, roof, at least 35 m² and 3 m height,
and excludes the existing catalogue, matching tour map features and intersections
covering more than 8% of a candidate with a retained site. Duplicate survey
IDs resolve to the larger footprint. The result has 283,734 candidates.

* Height contributes up to 28 points, footprint 16, roof complexity 5, proximity
  to a major or connecting road 18, and closeness to the town hall 12. The
  capped logarithms keep large industrial buildings from dominating.
* Public uses, named and historic places, attractions and services add up to
  26 points. Minor structures lose 24 points, industrial ones 6. Road
  distances use the nearest edge of the footprint in EPSG:25832. A matching
  building must cover over 45% of it. Points in a courtyard do not count.
* Reserve the highest-scoring candidate with at least 24 points per 500 m
  square, then fill by score citywide. Skip overlaps above 70% of the smaller
  footprint. The selected 250,000 span 2,571 squares and 822 tiles. 72,591 are
  within 50 m of an indexed road. This is a driving-oriented heuristic.
  It does not use customer locations, route history or live popularity.

The original 50,000 IDs are a subset of this selection. The releases use
identical inventory, source tile ordinals, facade families, scoring and
neighbourhood reservations. The larger selection rejects 87 substantial
overlaps before reaching 250,000. The final numeric rank sorts all accepted
buildings by score and ID, so a reserved local leader can move down the
list. Use `--total 50000` to reproduce the earlier selection.

To check continuity against the published Lite/Full split, extract the
original table from that revision. Run the audit after packing. It checks
the 50,000 original IDs, their exact source positions and facade hints,
rejects duplicate or substituted IDs and counts the 200,000 additions.

```sh
git show e27c0806ab9cbf928d143a5b56d3d5b59474acee:tools/landmarks/region/selection.tsv > "$DATA/previous.tsv"
python -m region.audit --previous "$DATA/previous.tsv" "$DATA/export"
```

## Reproduce the input

Use a separate working directory and Python 3.12. Run from the repository
root. Set the numeric libraries to one thread for a bounded working set.

```sh
export PYTHONPATH="$PWD/tools/landmarks"
export OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1 OSMIUM_POOL_THREADS=1
python -m pip install numpy==1.26.4 mapbox-earcut==2.1.0 shapely==2.2.0 pyproj==3.8.0 \
  lxml==6.2.1 Pillow==13.0.0 osmium==4.4.0 requests==2.34.2 inflate64==1.0.4
DATA=/path/to/local-inputs
REGION="$PWD/tools/landmarks/region"
(cd "$DATA/full" && sha256sum -c "$REGION/survey.sha256")
python -m region.extract "$DATA/full" "$REGION/selection.tsv" "$DATA/objects"
```

Place the five ZIPs in `$DATA/full` using the file names and base URL in
[city_zip.py](../city_zip.py). Do not expand the archives. The streaming
reader checks the length and CRC of each XML file and sampled JPEG. It handles
Deflate64, Deflate and stored files, including the numbered Area 2 photo
atlases. The reader writes an atomic compressed cache per survey tile. A
rerun checks its identities and checksum. Linux defaults to a single
short-lived child per tile to release native memory. For parallel runs assign
disjoint `--areas` and give each reader a separate memory limit.

Cache format 2 excludes a misattributed exterior installation only if
its complete bounding box is more than 80 metres beyond the building's
footprint bounds along an axis. The check runs before measuring the roof
height, collecting walls for headlights or drawing any faces. It leaves whole
building parts and connected projections intact. In Area 2, for example,
the survey assigns a small shaft over a kilometre away to
`DEHHALKAn0000j4t`. Its two roof planes and four house walls remain.
Earlier caches are regenerated from the original archives.

To inspect or change the selection, build fresh local databases and compare
your result with the version in Git. These intermediate files stay outside
the repository.

```sh
python -m region.survey_source "$DATA/full" "$DATA/inventory.db"
python -m region.streets "$DATA/hamburg-latest.osm.pbf" "$DATA/streets.db"
python -m region.rank "$DATA/inventory.db" "$DATA/streets.db" "$DATA/scores.db" "$DATA/selection.tsv"
cmp "$DATA/selection.tsv" "$REGION/selection.tsv"
python -m unittest discover -s tools/landmarks -p 'test_*.py'
```

The [coverage map](../../../docs/screens/hamburg-model-coverage.svg) uses
the [20 May 2026 Hamburg ALKIS boundaries](https://suche.transparenz.hamburg.de/dataset/alkis-verwaltungsgrenzen-hamburg31).
Download the archived [GeoJSON ZIP](https://archiv.transparenz.hamburg.de/hmbtgarchive/HMDK/verwaltungsgrenzen_json_255585_snap_14.zip)
as `$DATA/administration.zip`. [distribution.py](distribution.py) checks its
SHA-256, assigns exactly one quarter to each footprint using an interior
point, and draws the density grid from the original ranking cells. Five
buildings cross the city border with that point outside Hamburg. For these,
the atlas uses a point inside the largest in-city intersection. The model
keeps its entire surveyed geometry. The 250,000
buildings cover seven boroughs and 103 quarters. Neuwerk lies outside this
survey. District boundaries are simplified, © Freie und Hansestadt Hamburg,
LGV, dl-de/by-2-0.

```sh
python -m region.distribution "$DATA/administration.zip" "$DATA/scores.db" \
  docs/screens/hamburg-model-coverage.svg --web docs/gallery/stadtteile.json
cp docs/screens/hamburg-model-coverage.svg docs/gallery/media/abdeckung.svg
```

The optional [gallery](../../gallery/README.md) display uses a metre grid.
Coordinates are eastings minus 548000 and 5956000 minus northings, in
EPSG:25832. The 250,000 points are interior points, rounded to the nearest
metre after assigning their quarters. The outlines use a 22 m simplification
tolerance. Keep the two map copies identical so the gallery can be served
as a self-contained directory. The derived points use the same source
attribution and ODbL terms as the selection.

## Model and pack the buildings

```sh
python -m region.models "$REGION/selection.tsv" "$DATA/objects" "$DATA/models.db"
python -m region.pack "$DATA/export" "$DATA/models.db"
python -m region.audit "$DATA/export"
(cd "$DATA/export" && sha256sum -c blocks.sha256)
```

The modelling step can resume after any tile. Use `--part 1 3`, `--part 2 3`
and `--part 3 3` with separate output databases to balance three processes
by the number of buildings. Each tile belongs to exactly one job. Alternatively
use disjoint `--areas`. Supply all databases to the
packer. The packer checks every ID against the selection and writes to a new
directory. `--sample` is for testing incomplete input locally. The audit decodes
every block, verifies the index, extents, triangle indices, lights and pane
positions, and requires 250,000 buildings by default.

[models.py](models.py) uses the tour's survey projection, wall and roof
triangulation, architectural bays, colour samples and light flags. Openings,
sills, cornices and lit rooms are illustrative. Each vertical rectangle only
needs two opposite corners. The GPU reconstructs all four vertices on the
original wall plane. At a distance each model uses its own footprint,
including interior rings, an approximate flat roof and a few light points.

### Disk layout

The little-endian files use centimetres relative to a geographic origin.
[pack.py](pack.py) groups buildings into 256 m squares in EPSG:25832 and
subdivides dense areas along their longer axis. It keeps whole buildings
together. Detail offsets are absolute within the named file.

* `blocks.pc3` holds a 24-byte header (`PRIOHN02`, block count, file length,
  detail shard count, building count) and one 80-byte index entry per block.
  Each entry starts with longitude and latitude as doubles,
  then half-width, half-depth, highest and lowest z in metres as floats.
  Twelve unsigned 32-bit values give the building count, overview offset,
  overview vertex, index and light counts, detailed vertex, index and panel
  counts, shard number, offset in that shard, compressed length and best rank.
* `overview-NN.pc3` starts with `PRIOHO01`, its 32-bit page number and a
  zero reserved word. Dividing the overview offset by 32 MiB gives the page
  number. The remainder is the absolute offset in that page. Start a new
  page just before a whole block would cross the 32 MiB limit. This keeps
  each read-only mapping small even on 32-bit devices. Each block contains
  10-byte vertices (three signed 16-bit coordinates, RGB and a light byte),
  then light points in the same format, then unsigned 16-bit indices.
* Each `detail-NN.pc3` starts with `PRIOHD01`, its 32-bit shard number and a
  reserved word. Each following block is an independent zlib stream. It
  expands to 10-byte vertices, unsigned indices (16 bits up to 65,535 vertices,
  otherwise 32) and 16-byte panels (two positions, RGB and a light byte).
  The target per block is 900 KiB with a 4 MiB limit. Each shard is at most
  32 MiB. No local database, XML or texture atlas ships with the app.

## Overlap with the base map

```sh
python -m region.coverage "$DATA/export/coverage.pc3" "$DATA/models.db"
python -m region.fronts "$DATA/objects" "$DATA/export/fronts.pc3"
python -m region.labels "$DATA/export"
(cd "$DATA/export" && LC_ALL=C sha256sum *.pc3 > blocks.sha256)
python -m region.audit --installed "$DATA/export"
c++ -O2 -Wall -Wextra -Werror -std=c++17 -pthread tools/landmarks/test_district.cpp -lz -o "$DATA/check-district"
"$DATA/check-district" "$DATA/export"
c++ -O2 -Wall -Wextra -Werror -std=c++17 -Iandroid/app/src/main/cpp/vendor \
  tools/landmarks/test_visibility.cpp -lz -o "$DATA/check-visibility"
"$DATA/check-visibility" "$DATA/export"
```

[coverage.py](coverage.py) projects the model footprints to z13 and z14 with
the same 4096-unit grid and tile margins as the tour. It sweeps directed
edges at the centre of each row. A nonzero winding count covers overlapping
roof outlines only once and leaves courtyards open. The big-endian
`coverage.pc3` stores a 20-byte header (`PRIOHM01`, tile count, length,
building count), followed by 20-byte entries (16-bit z, x, y, reserved,
32-bit offset, length, inflated length). Each zlib stream contains its first
and exclusive last row, then the span count for each row and all half-open x
intervals. Coordinates and counts are 16-bit integers. Each stream is
bounded to 2 MiB. The generator reads back and validates every span.

The native reader tests above also simulate panning away during a read,
a damaged stream, invalid indices and stopping with a full queue. They
run on a host with a C++17 compiler and zlib headers. No Android device is
needed. The [visibility test](../test_visibility.cpp) compares 1,000
seeded portrait and landscape views to a full projection of every block.
The Android instrumentation tests additionally exercise compressed
tile responses, map presentation, the 3D switch, lighting and GL uploads.

The style and the renderer share a validated, read-only catalogue of the
original tour. If it cannot be opened, the app leaves the standard tile URLs
and extrusions alone. If a district shard is missing, the map retains the
original tour and its own tile cache. The same applies if a required
overview page is missing, out of order or the wrong length. The instrumentation test
`LandmarkTilesTest#styleUsesOnlyRenderableBuildingPacks` expects both packs
by default. On disposable test builds without one shard use
`-e landmarkPack tour`. On builds without `hamburg.pc3` use
`-e landmarkPack none`.

## Headlights

The headlight ray caster normally reads walls from the vector tiles. A
replaced footprint no longer has a visible vector extrusion. [fronts.py](fronts.py)
therefore cuts the survey walls at jambs and records the lower 5.2 metres
for this pass. It preserves the space below elevated walkways. It skips
surfaces that are too short, sloped or entirely above the beam.

`fronts.pc3` uses big-endian integers and a 20-byte header (`PRIOHW01`,
cell count, length, building count). Each cell has two 16-bit geographic grid
coordinates (in 0.002 degrees), a 32-bit file offset and a 32-bit segment count.
Each 10-byte segment has four signed 16-bit endpoints in ten-millionths of a
degree relative to the cell origin, followed by the bottom and top heights in
decimetres. Segments run along the face with the outward normal to the right.
The app reads only cells near the car on the existing lighting worker.

## Street names

The base map still has the outlines of the original buildings. The road
label layout uses those outlines for ordinary facades. [labels.py](labels.py)
supplements the tour's collision points with measured vertices from roofs
at least 40 m high. Each 18 m cell of a block contributes at most one point.
The combined `clearance.json` replaces the tour-only source in memory. The
map does not need a separate label layer for each building.

## Packaging

The 2.33.0 set contains 250,000 buildings in 8,159 spatial blocks. Three
overview pages hold 5,021,928 triangles and 1,430,281 light points. The
24 detail shards encode 51,528,128 triangles and 34,177,073 rectangular
panels, including 1,986,628 lit panels. All 32 files together occupy
1,012,276,847 bytes before APK packaging. The largest decoded detail block
occupies 1,617,262 bytes.

Eight models have distant detached installations excluded by the source
filter. These include two of the original set. All 50,000 original IDs
remain, with their original coordinates, styles and sampling hints.

The 2.31.0 set has 5,691 spatial blocks in 11 detail shards, 22,805,687
survey and facade triangles plus 16,946,532 rectangular details. Of those
rectangles 1,066,303 are lit. The overview uses 1,450,346 triangles and
557,315 light points. The packed files occupy 423,641,889 bytes including
the manifests before packaging.

Replace the entire contents of `android/app/src/libre/assets/landmarks/region/`
with the verified output. Lite excludes that directory, including the
alternate coverage masks, ground-level walls and street-name anchors.
Keep the PC3 files uncompressed in the APK. The indexed detail streams are
already compressed. The native reader maps each overview page and uses random
reads for individual blocks. It shares the mappings and descriptors across
map views. A first pass rejects groups of blocks outside the camera using
their combined bounds, including height and overhangs. Visible blocks
retain the same individual clip tests and levels of detail. A view keeps
at most 8 MiB of off-screen overview geometry for up to twelve frames.
Each active view has its own GL buffers, a 24 MiB detail limit, and at most
one decoder. Each request replaces the previous camera's pending block list.
The staging queue holds up to six ready blocks, normally up to 3 MiB. A
single larger block can occupy the queue alone. The HTTP tile worker keeps
at most 4 MiB of decoded coverage. No new map service is required.
