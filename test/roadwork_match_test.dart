import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/roadwork_match.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/traffic_match.dart';

import 'roadwork_fixture.dart';

void main() {
  final route = workRoute();
  List<RoadworkMatch> hits({
    DriveRoute? path,
    String? xml,
    List<RoadCrossing> crossings = const [],
  }) =>
      matchRoadworks(path ?? route, snapshot(xml ?? member()).items, crossings);

  test(
    'use current street and direction, preserve forward travel on repeated laps',
    () {
      final hit = hits().single;
      expect(hit.offset, closeTo(route.totalMeters / 2, .01));
      expect(hit.direction, WorkDirection.aligned);
      expect(hits(path: workRoute(lat: [53.555, 53.545])), isEmpty);
      expect(hits(path: workRoute(street: 'Musterstr.')), hasLength(1));
      expect(
        hits(path: workRoute(street: 'Nebenstraße', lon: 10.00002)),
        isEmpty,
      );
      expect(hits(path: workRoute(street: '')), isEmpty);
      expect(hits(path: workRoute(lon: 10.0004)), isEmpty);
      expect(hits(path: workRoute(street: 'Muster')), isEmpty);
      final loop = workRoute(lat: [53.545, 53.555, 53.545, 53.555]);
      final visits = hits(path: loop);
      expect(visits, hasLength(2));
      expect(
        hits(
          path: loop,
          xml: member(scope: 'Beide Fahrtrichtungen'),
        ),
        hasLength(3),
      );
      final left = roadworkNotices(
        loop,
        visits,
        now: workNow,
        along: visits.first.end,
      );
      expect(left.single.match.offset, visits.last.offset);
      expect(
        left.single.ahead,
        closeTo(visits.last.offset - visits.first.end, .01),
      );
    },
  );

  test(
    'bridge, tunnel and ambiguous direction cannot become a drive alert',
    () {
      for (final kind in ['bridge', 'tunnel']) {
        expect(
          hits(
            crossings: [
              (start: 500, end: 600, kind: kind, name: 'Musterstraße'),
            ],
          ),
          isEmpty,
        );
      }
      for (final scope in [
        'Richtung Süden, dann Richtung Norden',
        'stadtauswärts',
        'Fahrtrichtung Beispielstadt',
      ]) {
        final result = roadworkNotices(
          route,
          hits(xml: member(scope: scope)),
          now: workNow,
          along: 0,
        );
        expect(result.single.match.direction, WorkDirection.ambiguous);
        expect(result.single.showOnDrive, isFalse);
      }
      expect(
        roadworkNotices(
          route,
          hits(path: workRoute(lon: 10.0002)),
          now: workNow,
          along: 0,
        ).single.showOnDrive,
        isFalse,
      );
    },
  );

  test('future dates, night shifts, revoked works and uncertain arrival', () {
    expect(hits(xml: member(scope: 'Vollsperrung wurde aufgehoben')), isEmpty);
    final tomorrow = hits(xml: member(begin: '27.12.2026'));
    expect(roadworkNotices(route, tomorrow, now: workNow, along: 0), isEmpty);
    final near = roadworkNotices(
      route,
      tomorrow,
      now: DateTime.utc(2026, 12, 26, 22, 59, 10),
      along: 0,
    ).single;
    expect(near.overlap, closeTo(.5, .01));
    final nights = hits(
      xml: member(scope: 'Täglich 22 bis 6 Uhr, Richtung Nord'),
    );
    expect(roadworkNotices(route, nights, now: workNow, along: 0), isEmpty);
    expect(
      roadworkNotices(
        route,
        nights,
        now: DateTime.utc(2026, 12, 26, 23),
        along: 0,
      ),
      hasLength(1),
    );
    final old = hits(xml: member(updated: '2025-12-01T10:00:00'));
    expect(
      roadworkNotices(route, old, now: workNow, along: 0).single.showOnDrive,
      isFalse,
    );
  });

  test('cardinal abbreviations also distinguish east from west', () {
    final east = workRoute(lat: [53.55, 53.55], longitudes: [9.99, 10.01]);
    final west = workRoute(lat: [53.55, 53.55], longitudes: [10.01, 9.99]);
    final eastward = member(scope: 'Fahrstreifen gesperrt Ri. Osten');
    final westward = member(scope: 'Einengung Fahrtrichtung Westen');
    expect(
      hits(path: east, xml: eastward).single.direction,
      WorkDirection.aligned,
    );
    expect(hits(path: east, xml: westward), isEmpty);
    expect(hits(path: west, xml: eastward), isEmpty);
    expect(
      hits(path: west, xml: westward).single.direction,
      WorkDirection.aligned,
    );
    expect(hits(xml: member(scope: 'Ri. Süd gesperrt')), isEmpty);
    expect(
      hits(xml: member(scope: 'Ri. Beispielhafen gesperrt')).single.direction,
      WorkDirection.ambiguous,
    );
  });

  test(
    'highway references and qualified directions never cross carriageways',
    () {
      final path = workRoute(street: 'A 7');
      expect(
        hits(
          path: path,
          xml: member(title: 'A7 / Testort'),
        ),
        hasLength(1),
      );
      expect(
        hits(
          path: path,
          xml: member(title: 'A 70 / Testort'),
        ),
        isEmpty,
      );
      for (final scope in [
        'Richtung Norden frei',
        'Umleitung Richtung Süden',
        'Fahrtrichtung Norden und Süden',
        'Richtung Norden nicht gesperrt',
      ]) {
        final result = hits(xml: member(scope: scope)).single;
        expect(result.direction, WorkDirection.ambiguous, reason: scope);
      }
      final times = hits(
        xml: member(scope: 'Täglich 22–6 Uhr ist die Sperrung aufgehoben'),
      );
      expect(
        roadworkNotices(route, times, now: workNow, along: 0),
        hasLength(1),
      );
      expect(
        roadworkNotices(
          route,
          times,
          now: DateTime.utc(2026, 12, 26, 23),
          along: 0,
        ),
        isEmpty,
      );
    },
  );

  test(
    'negation, partial flow coverage and future closures are not conflicts',
    () {
      RoadworkNotice check(String scope, double end) => roadworkNotices(
        route,
        hits(xml: member(scope: scope)),
        now: workNow,
        along: 0,
        traffic: RouteTraffic(
          route: route,
          at: workNow,
          start: 0,
          seconds: 100,
          reference: null,
          sections: [RoadSection(500, end, 0)],
        ),
      ).single;
      expect(
        check('Keine Vollsperrung Richtung Norden', 600).conflict,
        isFalse,
      );
      for (final scope in [
        'Vollsperrung des Radwegs Richtung Norden',
        'Gehweg in Richtung Norden voll gesperrt',
        'Vollsperrung der Ausfahrt Richtung Norden',
      ]) {
        final notice = check(scope, 600);
        expect(notice.conflict, isFalse);
        expect(notice.match.mentionsClosure, isFalse);
        expect(notice.kind, 'Baustelle');
      }
      expect(check('Vollsperrung Richtung Norden', 550).conflict, isFalse);
      expect(
        check(
          'Vollsperrung Richtung Norden täglich 11:01–14 Uhr',
          600,
        ).conflict,
        isFalse,
      );
    },
  );

  test(
    'traffic adjusts passage once, conflicting flow and provider tunnel',
    () {
      final notices = hits(
        xml: member(scope: 'Vollsperrung in Richtung Norden'),
      );
      RouteTraffic live({bool tunnel = false, int level = 0, int age = 0}) =>
          RouteTraffic(
            route: route,
            at: workNow.subtract(Duration(minutes: age)),
            start: 0,
            seconds: 150,
            reference: null,
            source: 'Test',
            sections: [RoadSection(500, 600, level)],
            tunnels: tunnel ? const [RoadSection(500, 600, 0)] : const [],
          );
      List<RoadworkNotice> check(RouteTraffic info) => roadworkNotices(
        route,
        notices,
        now: workNow,
        along: 0,
        traffic: info,
      );
      final hit = check(live()).single;
      expect(hit.enter.difference(workNow).inSeconds, 73);
      expect(hit.conflict, isTrue);
      expect(
        hit.label,
        contains('möglich · Hamburg · Angaben widersprüchlich'),
      );
      expect(check(live(level: 2)).single.label, contains('Vollsperrung'));
      expect(check(live(tunnel: true)), isEmpty);
      expect(check(live(level: 2)).single.flow, 2);
      expect(check(live(age: 4)).single.flow, isNull);
      expect(route.seconds, 100);
    },
  );
}
