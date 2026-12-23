import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/place_rank.dart';
import 'package:priobike/drive/route.dart' show Place;

const _origin = LatLng(53.55, 10.0);
const _near = LatLng(53.551, 10.0);
const _far = LatLng(48.137, 11.575);

void main() {
  test(
    'matches transliterations, unaccented and decomposed German spellings',
    () {
      const target = Place('Café, Müllerstraße 12a, 80331 München', _far);
      const other = Place('Café, Mühlenweg 12a, 20095 Hamburg', _near);
      for (final query in [
        'Muellerstr. 12 A, Muenchen',
        'Muller Strasse 12a munchen',
        'CAFÉ   MU\u0308LLERSTRAẞE  12A',
        '80331 cafe muellerstr. 12a',
      ]) {
        expect(
          rankPlaces(query, _origin, [other, target]).first,
          same(target),
          reason: query,
        );
      }
    },
  );

  test(
    'a requested city beats nearby namesakes and incidental brand words',
    () {
      const nearby = Place('Rathaus, 20095 Hamburg', _near);
      const incidental = Place('München Rathaus, Hamburg', _near);
      const target = Place('Rathaus, Marienplatz 8, 80331 München', _far);
      for (final q in [
        'rathaus münchen',
        'Muenchen Rathaus',
        '80331 Rathaus',
      ]) {
        expect(
          rankPlaces(q, _origin, [nearby, incidental, target]).first,
          target,
        );
      }
      expect(rankPlaces('Rathaus', _origin, [target, nearby]).first, nearby);
    },
  );

  test('house numbers, suffixes and full postcodes are not fuzzy matches', () {
    const exact = Place('Parkweg 12a, 80331 München', _far);
    const street = Place('Parkweg, 80331 München', _near);
    const base = Place('Parkweg 12, 80331 München', _near);
    const suffix = Place('Parkweg 12b, 80331 München', _near);
    const longer = Place('Parkweg 120, 80331 München', _near);
    const zip = Place('Parkweg 12a, 80332 München', _near);
    final hits = rankPlaces('parkweg 12 A 80331', _origin, [
      suffix,
      longer,
      base,
      zip,
      street,
      exact,
    ]);
    expect(hits.first, exact);
    expect(hits.indexOf(base), lessThan(hits.indexOf(street)));
    expect(hits.indexOf(street), lessThan(hits.indexOf(suffix)));
    expect(hits.indexOf(street), lessThan(hits.indexOf(longer)));
    expect(
      rankPlaces('Parkweg 12', _origin, [longer, exact, base]).first,
      base,
    );
    expect(rankPlaces('80331', _origin, [zip, exact]).first, exact);
  });

  test(
    'recognizes typos, prefixes and words within compound offline labels',
    () {
      const target = Place('Rathausmarkt', _far, offline: true);
      const other = Place('Stadtpark', _near, offline: true);
      for (final q in [
        'rathau',
        'Rathausmakrt',
        'Rathusmarkt',
        'Rathhausmarkt',
        'Rathausmarkz',
        'hausmarkt',
        'Rathaus Markt',
      ]) {
        expect(
          rankPlaces(q, _origin, [other, target]).first,
          same(target),
          reason: q,
        );
      }
      const split = Place('Rathaus Markt', _far, offline: true);
      expect(rankPlaces('rathausmarkt', null, [other, split]).first, split);
    },
  );

  test(
    'the local airport precedes airport hotels, cargo and overseas namesakes',
    () {
      const airport = Place(
        'Hamburg Airport (Flughafen), Flughafenstraße, 22335 Hamburg',
        LatLng(53.632, 10.006),
      );
      const hotel = Place(
        'Hotel, Hamburg Airport, Flughafenstraße 1, 22335 Hamburg',
        LatLng(53.631, 10.005),
      );
      const namesake = Place(
        'Hamburg Airport, Heltz Road, 14085 Hamburg, Vereinigte Staaten',
        LatLng(42.70, -78.914),
      );
      const freight = Place(
        'Hamburg Airport Cargo Center, Hamburg',
        LatLng(53.621, 10.009),
      );
      final candidates = [hotel, namesake, freight, airport];
      expect(
        rankPlaces('Hamburg Airport', _origin, candidates).first,
        same(airport),
      );
      expect(
        rankPlaces('Hamburg Airport Heltz Road', _origin, candidates).first,
        same(namesake),
      );
    },
  );

  test('distinguishes a primary destination from its address', () {
    const station = Place('Köln Hauptbahnhof, 50667 Köln', _far);
    const nearby = Place('Bäckerei, Bahnhofstraße 2, Köln', _near);
    expect(rankPlaces('Koeln Hbf', _origin, [nearby, station]).first, station);
    const city = Place('Köln', _far);
    for (final query in ['Köln', 'Koeln', 'Koln']) {
      expect(rankPlaces(query, _origin, [nearby, city]).first, city);
    }
  });

  test(
    'identical nearby labels collapse, other entrances and towns survive',
    () {
      const first = Place('Königstraße 2a, Bonn', _origin);
      const duplicate = Place('KOENIGSTR. 2 A, Bonn', LatLng(53.55007, 10));
      const other = Place('Königstraße 2b, Bonn', _near);
      const elsewhere = Place('Königstraße 2a, Bonn', _far);
      const input = [first, duplicate, other, elsewhere];
      final hits = rankPlaces('Königstraße', null, input);
      expect(hits, [first, other, elsewhere]);
      expect(input, hasLength(4));
    },
  );

  test('a missing postcode can be a duplicate, a different one cannot', () {
    const complete = Place('Lindenweg 1, 12345 Bonn', _origin);
    const duplicate = Place('Lindenweg 1, Bonn', LatLng(53.55003, 10));
    const other = Place('Lindenweg 1, 12346 Bonn', LatLng(53.55004, 10));
    expect(rankPlaces('Lindenweg 1', null, [duplicate, complete, other]), [
      duplicate,
      other,
    ]);
    expect(rankPlaces('Lindenweg 1', null, [complete, duplicate, other]), [
      complete,
      other,
    ]);
  });

  test(
    'proximity breaks equal text matches without reordering unknown aliases',
    () {
      const far = Place('Apotheke, Bremen', _far);
      const near = Place('Apotheke, Oldenburg', _near);
      const rows = [far, near];
      expect(rankPlaces('apotheke', null, rows), rows);
      expect(rankPlaces('apotheke', _origin, rows), [near, far]);
      expect(rankPlaces('pharmacy', _origin, rows), rows);
      expect(rankPlaces(' ', _origin, rows), rows);
      expect(rankPlaces('apotheke', const LatLng(94, 0), rows), rows);
    },
  );
}
