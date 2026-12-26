import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/hamburg_roadworks.dart';
import 'package:priobike/drive/roadwork_feed.dart';

import 'roadwork_fixture.dart';

void main() {
  test(
    'real WFS contract, longitude first, count members despite zero header',
    () async {
      final client = MockClient((req) async {
        expect(req.method, 'GET');
        expect(
          req.url.toString(),
          'https://geodienste.hamburg.de/hh_wfs_baustellen?service=WFS&version=2.0.0&request=GetFeature&typeNames=de.hh.up:baustelle&srsName=EPSG:4326',
        );
        expect(req.body, isEmpty);
        expect(req.followRedirects, isFalse);
        return http.Response.bytes(
          utf8.encode(collection(member(title: 'Musterstraße &amp; Brücke'))),
          200,
        );
      });
      final result = await fetchRoadworks(client, () => workNow);
      expect(result.stamp, workNow);
      expect(result.received, workNow);
      expect(result.partial, isFalse);
      final work = result.items.single;
      expect(work.title, 'Musterstraße & Brücke');
      expect(work.point.latitude, 53.55);
      expect(work.point.longitude, 10);
      expect(work.updated, DateTime.utc(2026, 12, 25, 9));
      expect(work.organization, 'Testbetrieb');
      expect(result.fresh(workNow.add(const Duration(minutes: 30))), isFalse);
      expect(
        result.fresh(workNow.subtract(const Duration(seconds: 1))),
        isFalse,
      );
    },
  );

  test('unknown members, swapped axes, CRS, validity and conflicting IDs', () {
    for (final broken in [
      member(pos: '53.55 10'),
      member(pos: 'NaN NaN'),
      member().replaceAll('EPSG:4326', 'EPSG:25832'),
      member(begin: '31.02.2026'),
      member(scope: ''),
      member().replaceAll('hh:umfang', 'hh:unexpected'),
      member() + member(scope: 'Aufgehoben'),
    ]) {
      final result = snapshot(broken + member(id: 'ok'));
      expect(result.partial, isTrue);
      expect(result.items, hasLength(1));
    }
    expect(snapshot(member().replaceAll('true', 'false')).items, isEmpty);
    expect(snapshot(member(updated: '')).items.single.updated, isNull);
    expect(
      snapshot(member(updated: '2026-12-30T09:00:00')).items.single.updated,
      isNull,
    );
    for (final xml in [
      collection(''),
      collection(member()).replaceAll('hh:baustelle', 'hh:falsch'),
      collection(member()).replaceAll('timeStamp', 'stamp'),
      '<ServiceException/>',
      '<html>no feed</html>',
      '<!DOCTYPE foo><foo/>',
    ]) {
      expect(() => RoadworkSnapshot.parse(xml, workNow), throwsFormatException);
    }
  });

  test('network and size errors never decode as an empty list', () async {
    for (final response in [
      http.Response('error', 503),
      http.Response.bytes(List.filled(2097153, 32), 200),
    ]) {
      await expectLater(
        fetchRoadworks(MockClient((_) async => response), () => workNow),
        throwsFormatException,
      );
    }
  });

  test(
    'one citywide request, offline exclusion, cancellation and backoff',
    () async {
      var now = workNow, calls = 0, events = 0;
      var request = Completer<RoadworkSnapshot>();
      final feed = RoadworkFeed(
        () => now,
        () => events++,
        load: (client, clock) {
          calls++;
          return request.future;
        },
      );
      final route = workRoute();
      await feed.refresh(workRoute(offline: true));
      await feed.refresh(workRoute(lon: 13));
      expect(calls, 0);
      final pending = feed.refresh(route);
      await feed.refresh(workRoute(lon: 10.1));
      expect(calls, 1);
      feed.reset();
      request.complete(snapshot(member()));
      await pending;
      expect(feed.snapshot, isNull);
      expect(events, 0);

      request = Completer()..complete(snapshot(member()));
      await feed.refresh(route);
      await feed.refresh(route);
      expect(calls, 2);
      expect(feed.notices(route, []), hasLength(1));
      now = workNow.add(const Duration(minutes: 11));
      request = Completer();
      final lost = feed.refresh(route);
      request.completeError(TimeoutException('test'));
      await lost;
      expect(feed.failed, isTrue);
      expect(feed.notices(route, []), isEmpty);
      await feed.refresh(route);
      expect(calls, 3);
      now = workNow.add(const Duration(minutes: 14));
      request = Completer()
        ..complete(
          snapshot(
            member(),
            stamp: workNow.subtract(const Duration(minutes: 1)),
          ),
        );
      await feed.refresh(route);
      expect(feed.failed, isTrue);
      now = workNow.add(const Duration(minutes: 16));
      request = Completer()
        ..complete(snapshot(member().replaceAll('true', 'false'), stamp: now));
      await feed.refresh(route);
      expect(feed.failed, isFalse);
      expect(feed.notices(route, []), isEmpty);
      expect(events, 4);
    },
  );
}
