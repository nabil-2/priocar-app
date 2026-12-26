import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/street_meter.dart';
import 'package:priobike/drive/meter_page.dart';

void main() {
  const p = LatLng(53.55, 10);
  StreetMeter site([Map<String, String> more = const {}]) => StreetMeter(
    CityFeature(
      'id',
      {
        'strasse': 'Tor',
        'movon': '09:00',
        'mobis': '24:00',
        'divon': '00:00',
        'dibis': '09:00',
        'tarifzone': '1',
        'minimalgebuehr_eur': '0.5',
        'gebuehr_eur_std': '4',
        'hoechstparkdauer_std': '2',
        ...more,
      },
      {'geom': p},
    ),
    p,
  );
  test('day boundary, minimum fee and upper limit', () {
    final m = site();
    expect(m.fee(DateTime.utc(2026, 1, 5, 7, 30), 34).cents, 50);
    expect(m.fee(DateTime.utc(2026, 1, 5, 22, 45), 60).cents, 400);
    expect(m.fee(DateTime.utc(2026, 1, 5, 22, 45), 121).exceeds, isTrue);
    expect(m.fee(DateTime.utc(2026, 1, 5, 22, 45), 121).cents, isNull);
    final overlap = site({'mobis': '01:00'});
    expect(overlap.fee(DateTime.utc(2026, 1, 5, 22, 45), 60).paid, 60);
  });
  test(
    'no implicit free Sunday, holiday or missing end; flags nearby zone conflicts',
    () {
      final sun = DateTime.utc(2026, 1, 4, 10),
          holiday = DateTime.utc(2026, 4, 6, 9);
      final m = site();
      expect(m.fee(sun, 60).cents, isNull);
      expect(m.fee(sun, 60, missingFree: true).cents, 0);
      expect(m.fee(holiday, 60).holiday, isTrue);
      expect(m.fee(holiday, 60).cents, isNull);
      expect(m.fee(holiday, 60, holidayNormal: true).cents, 400);
      expect(
        site({'sovon': '10:00'}).fee(sun, 60, missingFree: true).cents,
        isNull,
      );
      expect(m.differs(site({'tarifzone': '2'})), isTrue);
      expect(m.differs(site({'gebuehr_eur_std': '2'})), isTrue);
    },
  );
  testWidgets('only sends explicit timer seconds less return and buffer', (
    t,
  ) async {
    const channel = MethodChannel('priocar/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: ParkingTimer(9))),
    );
    await t.tap(find.text('Erinnerung zum Rückweg'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, '10');
    await t.enterText(find.byType(TextField).last, '3');
    await t.tap(find.text('Timer in der Uhr öffnen'));
    await t.pumpAndSettle();
    expect(calls, isEmpty);
    await t.enterText(find.byType(TextField).first, '42');
    await t.tap(find.text('Timer in der Uhr öffnen'));
    await t.pumpAndSettle();
    expect(calls.single.method, 'parkingTimer');
    expect(calls.single.arguments, 1800);
  });
}
