import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/street_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/flow_cameras.dart';
import 'roadwork_fixture.dart';

String camera(String layer, String name, double lat, {double lon = 10}) =>
    '''
<w:member><hh:$layer g:id="$name">
<hh:lage>$name</hh:lage>
<hh:anbieter_url>https://example.org/ignore</hh:anbieter_url>
<hh:geom><g:Point srsName="EPSG:4326"><g:pos>$lon $lat</g:pos></g:Point></hh:geom>
</hh:$layer></w:member>
''';

void main() {
  testWidgets(
    'camera lookup separate from warnings and sign section at 320 dp',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final drive = Drive(places: PlaceLibrary.memory());
      addTearDown(drive.dispose);
      await tester.runAsync(() async {
        await drive.routing.restore(await SharedPreferences.getInstance());
      });
      await tester.binding.setSurfaceSize(const Size(320, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StreetPreview(drive, workRoute()),
            ),
          ),
        ),
      );
      expect(drive.warnings, isFalse);
      final cameraTile = find.text('Verkehrskameras in Hamburg');
      await tester.ensureVisible(cameraTile);
      await tester.pumpAndSettle();
      expect(cameraTile.hitTestable(), findsOneWidget);
      await tester.tap(cameraTile);
      await tester.pumpAndSettle();
      expect(find.text('Jetzt abrufen'), findsOneWidget);
      drive.routing.setMunicipal(false);
      await tester.pumpAndSettle();
      expect(find.text('Jetzt abrufen'), findsNothing);
      drive.routing.setMunicipal(true);
      await tester.pumpAndSettle();
      final finder = find.text('Verkehrszeichen in Hamburg');
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test('merge both city layers by location and sort along route', () {
    final all = <FlowCamera>[];
    for (final layer in cameraLayers) {
      all.addAll(
        readCameras(
          Uint8List.fromList(
            utf8.encode(
              collection(
                camera(layer, 'Süd', 53.548) +
                    camera(layer, 'Nord', 53.551) +
                    camera(layer, 'Andere', 53.549, lon: 10.01),
              ),
            ),
          ),
          layer,
          workNow,
        ).rows,
      );
    }
    expect(cameraSites(workRoute(), all).map((s) => s.camera.label), [
      'Süd',
      'Nord',
    ]);
    expect(
      cameraSites(
        workRoute(lat: [53.555, 53.545]),
        all,
      ).map((s) => s.camera.label),
      ['Nord', 'Süd'],
    );
  });
  test(
    'one directory offline, no image access or provider URL follows',
    () async {
      final calls = <Uri>[];
      final client = MockClient((request) async {
        calls.add(request.url);
        if (calls.length == 1) return http.Response('', 503);
        return http.Response.bytes(
          utf8.encode(
            collection(
              camera(cameraLayers.last, 'A', 53.55),
              stamp: DateTime.now().toUtc(),
            ),
          ),
          200,
        );
      });
      final result = await loadCameras(client);
      expect(result.single.rows.single.label, 'A');
      expect(calls, hasLength(2));
      expect(
        calls.every(
          (u) => u.host == 'geodienste.hamburg.de' && !u.query.contains('bbox'),
        ),
        isTrue,
      );
      client.close();
    },
  );
}
