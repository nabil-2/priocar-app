import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/fuel_prices.dart';
import 'package:priobike/drive/fuel_search.dart';
import 'package:priobike/drive/itinerary_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';

const center = LatLng(53.5, 10);
const poi = Place('Freie Station', LatLng(53.51, 10));
const stops = [
  Place('Museum', LatLng(53.52, 10)),
  Place('Markt', LatLng(53.53, 10)),
];
const name = 'Test Ost, Weg 7, 01234 Stadt';
final reply = jsonEncode({
  'ok': true,
  'status': 'ok',
  'data': 'MTS-K',
  'stations': [
    {
      'lat': 53.501,
      'lng': 10,
      'name': 'Test Ost',
      'street': 'Weg',
      'houseNumber': '7',
      'postCode': 1234,
      'place': 'Stadt',
      'isOpen': true,
      'e5': 1.779,
      'e10': 1.759,
      'diesel': 1.649,
    },
    {
      'lat': 53.502,
      'lng': 10,
      'name': 'Test West',
      'isOpen': false,
      'e5': 0,
      'e10': false,
      'diesel': null,
    },
    {'lat': -95, 'lng': 9, 'name': 'Invalid'},
  ],
});

class _Roads extends RouteService {
  int lookups = 0;
  @override
  Future<List<Place>> stations(LatLng near, {required bool electric}) async {
    expect(electric, isFalse);
    lookups++;
    return [poi];
  }

  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    final path = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'duration': stops.length * 120,
          'distance': stops.length * 1000,
          'geometry': {
            'coordinates': [
              [here.longitude, here.latitude],
              for (final stop in stops)
                [stop.point.longitude, stop.point.latitude],
            ],
          },
        },
      ],
    });
    return (
      route: path,
      arrivals: [
        for (var i = 0; i < stops.length; i++) path.offsetAtVertex(i + 1),
      ],
    );
  }
}

class _Drive extends Drive {
  _Drive(_Roads service)
    : super(services: service, places: PlaceLibrary.memory()) {
    here = center;
  }
  @override
  bool get located => here != null;
  @override
  DateTime now = DateTime.utc(2026, 1, 1, 10);
  @override
  double? vehicleRangeMeters;
  final secure = <bool>[];
  @override
  Future<void> protectKey(bool visible) async => secure.add(visible);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const prices = MethodChannel('priocar/fuel_prices');
  late MethodChannel map;
  late _Drive d;
  late _Roads roads;
  bool saved = false;
  final queries = <Map>[];
  var pins = <List>[];
  final moves = <Map>[];
  final actions = <String>[];
  String? failure;
  Completer<String>? pending;
  Place? goal;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    roads = _Roads();
    d = _Drive(roads);
    goal = null;
    failure = null;
    saved = false;
    pending = null;
    queries.clear();
    actions.clear();
    pins = [];
    moves.clear();
    messenger.setMockMethodCallHandler(prices, (call) async {
      actions.add(call.method);
      if (call.method == 'list') {
        queries.add(call.arguments as Map);
        if (failure != null) {
          throw PlatformException(
            code: failure!,
            message: 'private error text',
            details: 23,
          );
        }
        return pending?.future ?? Future.value(reply);
      }
      if (call.method == 'save') {
        if (call.arguments == 'bad') throw PlatformException(code: 'invalid');
        saved = true;
      }
      if (call.method == 'clear') saved = false;
      return saved;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      final args = call.arguments;
      if (call.method == 'resize') {
        return {'width': args['width'], 'height': args['height']};
      }
      if (call.method != 'create') return null;
      expect(args['viewType'], 'priocar/fuel-map');
      final channel = map = MethodChannel("priocar/fuel-map/${args['id']}");
      messenger.setMockMethodCallHandler(channel, (event) async {
        if (event.method == 'center') return [53.5, 10.0];
        if (event.method == 'pins') {
          pins = (event.arguments as List).cast<List>();
        }
        if (event.method == 'move') moves.add(event.arguments as Map);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      return 1;
    });
  });
  tearDown(() {
    d.dispose();
    messenger.setMockMethodCallHandler(prices, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
  });
  Future<void> send(String event, [Object? data]) async {
    await messenger.handlePlatformMessage(
      map.name,
      map.codec.encodeMethodCall(MethodCall(event, data)),
      (data) => map.codec.decodeEnvelope(data!),
    );
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await Scrollable.ensureVisible(t.element(finder), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t, {
    bool plan = false,
    bool nav = false,
    bool Function()? rangeReview,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        darkTheme: driveTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Open'),
              onPressed: () async {
                if (rangeReview != null) {
                  await chooseFuel(
                    context,
                    d,
                    stops: stops,
                    preview: true,
                    rangeReviewActive: rangeReview,
                  );
                } else if (nav) {
                  await addFuelStop(context, d);
                } else if (plan) {
                  await Navigator.push<PlannedTrip>(
                    context,
                    MaterialPageRoute(builder: (_) => ItineraryPage(d, stops)),
                  );
                } else {
                  goal = await Navigator.push<Place>(
                    context,
                    MaterialPageRoute(builder: (_) => SearchPage(d)),
                  );
                }
              },
            ),
          ),
        ),
      ),
    );
    await tap(t, find.text('Open'));
    if (!nav && rangeReview == null) {
      await tap(t, find.text(plan ? 'Tankstopp hinzufügen' : 'Tankstellen'));
    }
    await send('idle', [53.5, 10.0, 10.4]);
    await t.pumpAndSettle();
    expect(queries, isEmpty);
    expect(roads.lookups, 0);
  }

  testWidgets('a change of theme retains the last settled viewport', (t) async {
    final platform = t.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await open(t);
    final original = map.name;
    await send('idle', [53.411, 10.181, 14.7]);
    await t.pumpAndSettle();
    platform.platformBrightnessTestValue = Brightness.dark;
    await t.pumpAndSettle();
    expect(map.name, isNot(original));
    final view = t.widget<AndroidView>(find.byType(AndroidView));
    expect(view.creationParams, {
      'lat': 53.411,
      'lon': 10.181,
      'zoom': 14.7,
      'night': true,
    });
    expect(queries, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  test(
    'price and opening fields retain missing values and never become zero',
    () {
      final data = FuelResults.decode(reply, center, 4, d.now);
      expect(data.stations, hasLength(2));
      expect(data.stations.first.place.name, name);
      final repeated = FuelResults.decode(
        reply.replaceFirst('Test Ost', 'Test Ost Weg 7'),
        center,
        4,
        d.now,
      );
      expect(repeated.stations.first.place.name, 'Test Ost Weg 7, 01234 Stadt');
      expect(data.stations.last.open, isFalse);
      expect(data.stations.last.prices, isEmpty);
      expect(data.stations.last.label(FuelGrade.e10), '–');
      expect(data.stale(d.now), isFalse);
      expect(data.stale(d.now.subtract(const Duration(seconds: 1))), isTrue);
      expect(data.stale(d.now), isTrue);
      expect(data.stale(d.now.add(const Duration(minutes: 5))), isTrue);
      final forward = FuelResults.decode(reply, center, 4, d.now);
      expect(forward.stale(d.now.add(FuelResults.lifetime)), isTrue);
      expect(forward.stale(d.now), isTrue);
      expect(
        () => FuelResults.decode('{"ok":false}', center, 4, d.now),
        throwsFormatException,
      );
    },
  );

  test(
    'a response delayed by a background pause is never marked current',
    () async {
      pending = Completer<String>();
      final waiting = FuelPrices.list(center, 4, () => d.now);
      d.now = d.now.add(const Duration(minutes: 8));
      pending!.complete(reply);
      await expectLater(waiting, throwsA(isA<RouteException>()));
      await expectLater(
        FuelPrices.list(center, 26, () => d.now),
        throwsA(isA<RouteException>()),
      );
      expect(queries, hasLength(1));
    },
  );

  testWidgets('small portrait, map unavailable and offline fallback', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    d.offlineMode = true;
    await open(t);
    await send('failed');
    await t.pumpAndSettle();
    expect(find.text('Karte neu laden'), findsOneWidget);
    expect(find.textContaining('Internet benötigt'), findsOneWidget);
    await tap(t, find.text('Hier suchen'));
    expect(roads.lookups, 0);
    expect(queries, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('empty search to Photon to destination without a key or range', (
    t,
  ) async {
    await open(t);
    await tap(t, find.text('Hier suchen'));
    expect(roads.lookups, 1);
    expect(queries, isEmpty);
    await tap(t, find.text(poi.name));
    expect(pins.single.last, isTrue);
    expect(moves.single['lat'], poi.point.latitude);
    await tap(t, find.text('Als Ziel auswählen'));
    expect(goal, same(poi));
    expect(d.route, isNull);
  });

  testWidgets(
    'one explicit lookup, local grade switching, map to list and expiry',
    (t) async {
      saved = true;
      await open(t);
      await tap(t, find.text('Hier suchen'));
      expect(queries.single, {'lat': 53.5, 'lng': 10.0, 'rad': 4.0});
      expect(pins.first[3], '1,779');
      expect(pins.last[3], '–');
      final first = pins.first.first;
      await tap(t, find.text('E10'));
      expect(pins.first[3], '1,759');
      await send('select', first);
      await t.pumpAndSettle();
      expect(find.text('E10 · 1,759 €/l'), findsOneWidget);
      expect(pins.first.last, isTrue);
      await tap(t, find.text('Diesel'));
      expect(pins.first[3], '1,649');
      expect(pins.first.last, isTrue);
      expect(queries, hasLength(1));
      expect(roads.lookups, 0);
      // The wall clock moved back three minutes while open.
      d.now = d.now.add(const Duration(minutes: 2));
      await t.pump(FuelResults.lifetime);
      await t.pumpAndSettle();
      expect(find.textContaining('Abruf veraltet'), findsOneWidget);
      expect(find.textContaining('Bei Abruf geöffnet'), findsNothing);
      expect(pins.first[3], '–');
      await t.pageBack();
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'ignore delayed reply after moving and ignore callbacks for old pins',
    (t) async {
      saved = true;
      await open(t);
      pending = Completer<String>();
      await t.tap(find.text('Hier suchen'));
      await t.pump();
      await send('moving');
      await send('idle', [53.4, 10.1, 13.0]);
      pending!.complete(reply);
      await t.pumpAndSettle();
      expect(pins, isEmpty);
      expect(queries, hasLength(1));
      await tap(t, find.text('Hier suchen'));
      final oldId = pins.first.first;
      await tap(t, find.text('Ohne Preise · Photon'));
      await send('select', oldId);
      await t.pumpAndSettle();
      expect(pins.single.last, isFalse);
      expect(find.text('Als Ziel auswählen'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'invalid keys, limits, failures are redacted and no silent fallback',
    (t) async {
      saved = true;
      await open(t);
      for (final (code, message) in [
        ('invalid', 'abgelehnt'),
        ('offline', 'nicht erreichbar'),
        ('limit', '23 s'),
        ('response', 'derzeit nicht verfügbar'),
      ]) {
        failure = code;
        await tap(t, find.text('Hier suchen'));
        expect(find.textContaining(message), findsOneWidget);
        expect(find.textContaining('private error text'), findsNothing);
      }
      expect(roads.lookups, 0);
      await tap(t, find.text('Ohne Preise · Photon'));
      expect(roads.lookups, 1);
      await t.pageBack();
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'secure entry, replacement and deletion never auto-fetch prices',
    (t) async {
      await open(t);
      await tap(t, find.text('Preise einrichten'));
      expect(t.widget<TextField>(find.byType(TextField)).obscureText, isTrue);
      await t.enterText(find.byType(TextField), 'bad');
      await tap(t, find.text('Schlüssel speichern'));
      expect(find.textContaining('Demo-Zugänge'), findsOneWidget);
      for (final action in ['Schlüssel speichern', 'Schlüssel ersetzen']) {
        await t.enterText(find.byType(TextField), 'synthetic input');
        await tap(t, find.text(action));
        await tap(t, find.byTooltip('Tankerkönig-Schlüssel'));
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
      }
      await tap(t, find.text('Schlüssel löschen'));
      await tap(t, find.text('Löschen'));
      expect(actions, ['status', 'save', 'save', 'save', 'clear']);
      expect(d.secure, [true, false, true, false, true, false]);
      expect(find.text('Preise einrichten'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
    },
  );

  testWidgets('the range review closes its actions when the reading expires', (
    t,
  ) async {
    var valid = true;
    await open(t, rangeReview: () => valid);
    await tap(t, find.text('Hier suchen'));
    await tap(t, find.text(poi.name));
    expect(find.text('Umweg prüfen'), findsOneWidget);
    valid = false;
    d.routing.configure(stop: true);
    await t.pumpAndSettle();
    expect(
      find.text('Reichweite oder Fahrt geändert. Bitte erneut prüfen.'),
      findsOneWidget,
    );
    expect(find.text('Umweg prüfen'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets('insert into an edited itinerary even with plenty of range', (
    t,
  ) async {
    d.vehicleRangeMeters = 300000;
    await open(t, plan: true);
    await tap(t, find.text('Hier suchen'));
    await tap(t, find.text(poi.name));
    await tap(t, find.text('Vor 1 · Museum'));
    await tap(t, find.text('Vor 2 · Markt').last);
    await tap(t, find.text('Als Zwischenstopp einfügen'));
    expect(
      t.getTopLeft(find.text('Museum')).dy,
      lessThan(t.getTopLeft(find.text(poi.name)).dy),
    );
    expect(
      t.getTopLeft(find.text(poi.name)).dy,
      lessThan(t.getTopLeft(find.text('Markt')).dy),
    );
    expect(d.route, isNull);
  });

  testWidgets('during navigation, confirm a checked road trip with all stops', (
    t,
  ) async {
    await d.startPlan(await d.planTrip(stops));
    await open(t, nav: true);
    await tap(t, find.text('Hier suchen'));
    await tap(t, find.text(poi.name));
    await tap(t, find.text('Umweg prüfen'));
    expect(find.textContaining('1,0 km Umweg'), findsOneWidget);
    expect(d.remainingStops, stops);
    await tap(t, find.text('Route mit Tankstopp übernehmen'));
    expect(d.remainingStops.first.point, poi.point);
    expect(d.remainingStops.first.fuelStop, isTrue);
    expect(d.remainingStops.skip(1), stops);
    expect(d.route!.station, same(d.remainingStops.first));
    expect(d.route!.stationMeters, d.route!.offsetAtVertex(1));
    expect(d.destination, stops.last);
  });
}
