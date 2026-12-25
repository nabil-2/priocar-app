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
  footprint. The selected 50,000 span 2,461 squares and 796 tiles. 30,009 are
  within 50 m of an indexed road. This is a driving-oriented heuristic.
  It does not use customer locations, route history or live popularity.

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
